#!/usr/bin/env python3
"""Day-0 bootstrap gate: ensures ECR images and GitOps tags exist before ArgoCD sync.

Runs inside Terraform's argocd-apps module (after ecr, cluster-addons [EKS + ArgoCD +
DefectDojo], and github-actions-config [GitHub Secrets/Variables] have finished).
If any microservice repository in ECR is empty or its gitops/<svc>/deployment.yaml still
references a placeholder/missing tag, dispatches the corresponding GitHub Actions CI
workflow and waits for completion before allowing ArgoCD to deploy workloads.
"""

import base64
import datetime
import json
import os
import re
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request


PLACEHOLDER_ACCOUNT = "000000000000.dkr.ecr"
GITHUB_API_BASE = "https://api.github.com"


def log(level: str, message: str) -> None:
    print(f"[{level}] {message}", flush=True)


def get_ecr_tags(region: str, repo_prefix: str, service: str) -> set[str]:
    repo_name = f"{repo_prefix}/{service}"
    cmd = [
        "aws",
        "ecr",
        "list-images",
        "--repository-name",
        repo_name,
        "--region",
        region,
        "--filter",
        "tagStatus=TAGGED",
        "--query",
        "imageIds[].imageTag",
        "--output",
        "json",
    ]
    result = subprocess.run(cmd, capture_output=True, text=True, check=False)
    if result.returncode != 0:
        log("WARN", f"Nao foi possivel consultar imagens do ECR '{repo_name}': {result.stderr.strip()}")
        return set()
    try:
        tags = json.loads(result.stdout or "[]")
        return {t for t in tags if isinstance(t, str) and t}
    except json.JSONDecodeError:
        return set()


def github_request(
    method: str,
    path: str,
    token: str,
    payload: dict | None = None,
) -> tuple[int, dict]:
    url = f"{GITHUB_API_BASE}{path}"
    data = json.dumps(payload).encode("utf-8") if payload is not None else None
    headers = {
        "Accept": "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
        "User-Agent": "togglemaster-day0-bootstrap",
    }
    if token:
        headers["Authorization"] = f"Bearer {token}"
    if data is not None:
        headers["Content-Type"] = "application/json"

    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=20) as resp:
            raw = resp.read().decode("utf-8")
            return resp.status, json.loads(raw) if raw else {}
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode("utf-8", errors="replace")
        try:
            body = json.loads(raw) if raw else {}
        except json.JSONDecodeError:
            body = {"message": raw[:300]}
        return exc.code, body


def get_gitops_image(repo: str, branch: str, service: str, token: str) -> str:
    encoded_branch = urllib.parse.quote(branch, safe="")
    status, data = github_request(
        "GET",
        f"/repos/{repo}/contents/gitops/{service}/deployment.yaml?ref={encoded_branch}",
        token,
    )
    if status != 200:
        return ""
    content_b64 = data.get("content", "")
    try:
        decoded = base64.b64decode(content_b64).decode("utf-8")
    except Exception:
        return ""
    match = re.search(r"^\s*image:\s*(\S+)", decoded, flags=re.MULTILINE)
    return match.group(1) if match else ""


def resolve_github_token() -> str:
    token = os.environ.get("GITHUB_TOKEN", "").strip()
    if token:
        return token
    if shutil.which("gh"):
        res = subprocess.run(["gh", "auth", "token"], capture_output=True, text=True, check=False)
        if res.returncode == 0 and res.stdout.strip():
            return res.stdout.strip()
    return ""


def parse_iso_utc(ts: str) -> float:
    return datetime.datetime.fromisoformat(ts.replace("Z", "+00:00")).timestamp()


def dispatch_workflow(repo: str, branch: str, service: str, token: str) -> None:
    workflow_file = f"ci-{service}.yml"
    status, body = github_request(
        "POST",
        f"/repos/{repo}/actions/workflows/{workflow_file}/dispatches",
        token,
        payload={"ref": branch},
    )
    if status not in (200, 201, 204):
        msg = body.get("message", str(body))
        raise RuntimeError(
            f"Falha ao disparar workflow '{workflow_file}' em {repo}@{branch} (HTTP {status}): {msg}"
        )
    log("INFO", f"Workflow '{workflow_file}' disparado na branch '{branch}'.")


def find_dispatched_run(
    repo: str,
    branch: str,
    service: str,
    token: str,
    since_epoch: float,
) -> dict | None:
    workflow_file = f"ci-{service}.yml"
    encoded_branch = urllib.parse.quote(branch, safe="")
    status, body = github_request(
        "GET",
        f"/repos/{repo}/actions/workflows/{workflow_file}/runs?event=workflow_dispatch&branch={encoded_branch}&per_page=5",
        token,
    )
    if status != 200:
        return None
    for run in body.get("workflow_runs", []):
        created_at = run.get("created_at")
        if created_at and parse_iso_utc(created_at) >= since_epoch:
            return run
    return None


def main() -> int:
    region = os.environ.get("AWS_REGION", "us-east-2").strip()
    repo_prefix = os.environ.get("ECR_REPOSITORY_PREFIX", "togglemaster").strip()
    services = [s.strip() for s in os.environ.get("SERVICES", "").split(",") if s.strip()]
    github_repo = os.environ.get("GITHUB_REPOSITORY", "").strip()
    github_branch = os.environ.get("GITHUB_BRANCH", "master").strip()
    auto_trigger = os.environ.get("AUTO_TRIGGER_CI", "false").strip().lower() == "true"
    timeout_seconds = int(os.environ.get("WAIT_TIMEOUT_SECONDS", "900"))

    if not services:
        log("INFO", "Nenhum servico configurado para verificacao no ECR.")
        return 0

    if not re.match(r"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$", github_repo):
        log("ERROR", f"GITHUB_REPOSITORY invalido: '{github_repo}' (esperado 'owner/repo').")
        return 1

    token = resolve_github_token()

    missing_services: list[str] = []
    for svc in services:
        ecr_tags = get_ecr_tags(region, repo_prefix, svc)
        gitops_image = get_gitops_image(github_repo, github_branch, svc, token)
        gitops_tag = gitops_image.rsplit(":", 1)[-1] if ":" in gitops_image else ""

        if not ecr_tags:
            log("INFO", f"{svc}: nenhuma imagem encontrada no ECR ({repo_prefix}/{svc}).")
            missing_services.append(svc)
        elif gitops_image and PLACEHOLDER_ACCOUNT in gitops_image:
            log("INFO", f"{svc}: manifesto GitOps ainda aponta para placeholder ({gitops_image}).")
            missing_services.append(svc)
        elif gitops_tag and gitops_tag not in ecr_tags:
            log("INFO", f"{svc}: tag '{gitops_tag}' do GitOps nao encontrada no ECR.")
            missing_services.append(svc)
        else:
            log("OK", f"{svc}: imagem pronta no ECR ({gitops_tag or sorted(ecr_tags)[-1]}).")

    if not missing_services:
        log("OK", "Todas as imagens estao prontas no ECR e sincronizadas no GitOps. Liberando ArgoCD.")
        return 0

    if not auto_trigger:
        log(
            "INFO",
            f"Modo apresentacao/demo ativo (AUTO_TRIGGER_CI=false): pipelines de build NAO foram disparadas para {', '.join(missing_services)}. "
            "Infraestrutura, credenciais e ArgoCD prontos; dispare os workflows CI manualmente no GitHub Actions durante a demonstracao.",
        )
        return 0

    if not token:
        log(
            "ERROR",
            f"Servicos sem imagem no ECR: {', '.join(missing_services)}, mas GITHUB_TOKEN nao esta definido "
            "(nem ha sessao autenticada em 'gh auth login'). Defina GITHUB_TOKEN ou rode 'gh auth login' "
            "para disparar o CI automaticamente na ordem correta (ou defina AUTO_TRIGGER_CI=false).",
        )
        return 1

    log(
        "INFO",
        f"Iniciando bootstrap Day-0 das pipelines CI (ECR + DefectDojo + GitOps) para: {', '.join(missing_services)}",
    )
    dispatch_epoch = time.time() - 5.0
    for svc in missing_services:
        dispatch_workflow(github_repo, github_branch, svc, token)

    deadline = time.time() + timeout_seconds
    tracked_runs: dict[str, dict] = {}
    poll_interval = 15

    while time.time() < deadline:
        pending: list[str] = []
        failed: list[tuple[str, str, str]] = []

        for svc in missing_services:
            run = tracked_runs.get(svc)
            if run and run.get("status") == "completed":
                if run.get("conclusion") != "success":
                    failed.append((svc, str(run.get("conclusion")), str(run.get("html_url", ""))))
                continue

            if not run:
                run = find_dispatched_run(github_repo, github_branch, svc, token, dispatch_epoch)
                if run:
                    tracked_runs[svc] = run
                    log("INFO", f"{svc}: execucao detectada -> {run.get('html_url')}")
            else:
                run_id = run["id"]
                status_code, updated = github_request(
                    "GET",
                    f"/repos/{github_repo}/actions/runs/{run_id}",
                    token,
                )
                if status_code == 200:
                    tracked_runs[svc] = updated
                    run = updated

            if not run or run.get("status") != "completed":
                state = run.get("status", "aguardando_fila") if run else "aguardando_fila"
                pending.append(f"{svc}={state}")
            elif run.get("conclusion") != "success":
                failed.append((svc, str(run.get("conclusion")), str(run.get("html_url", ""))))
            else:
                log("OK", f"{svc}: pipeline concluida com sucesso ({run.get('html_url')}).")

        if not pending:
            if failed:
                log("ERROR", "Uma ou mais pipelines CI falharam durante o bootstrap Day-0:")
                for svc, conclusion, url in failed:
                    log("ERROR", f"  - {svc}: {conclusion} ({url})")
                return 1

            # Revalidacao final no ECR antes de liberar o ArgoCD
            still_missing = [s for s in missing_services if not get_ecr_tags(region, repo_prefix, s)]
            if still_missing:
                log(
                    "ERROR",
                    f"Pipelines concluidas, mas repositorios ECR ainda vazios: {', '.join(still_missing)}",
                )
                return 1

            log("OK", "Bootstrap Day-0 concluido: imagens no ECR, relatorios no DefectDojo e GitOps atualizado!")
            return 0

        remaining = int(deadline - time.time())
        log("INFO", f"Aguardando pipelines CI ({remaining}s restantes): {', '.join(pending)}")
        time.sleep(poll_interval)

    log("ERROR", f"Timeout de {timeout_seconds}s aguardando as pipelines CI concluirem.")
    return 1


if __name__ == "__main__":
    sys.exit(main())
