#!/usr/bin/env python3
"""Open, update, or auto-close a GitHub Issue whenever a CI/CD pipeline fails or recovers."""

import argparse
import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request


def github_request(method: str, url: str, token: str, payload: dict | None = None):
    headers = {
        "Authorization": f"Bearer {token}",
        "Accept": "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
    }
    data = None
    if payload is not None:
        headers["Content-Type"] = "application/json"
        data = json.dumps(payload).encode("utf-8")
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    with urllib.request.urlopen(req, timeout=20) as resp:
        raw = resp.read().decode("utf-8")
        return json.loads(raw) if raw else {}


def ensure_label(api_base: str, token: str, name: str, color: str):
    try:
        github_request("POST", f"{api_base}/labels", token, {"name": name, "color": color})
    except urllib.error.HTTPError as exc:
        if exc.code != 422:
            print(f"[WARN] Não foi possível garantir label '{name}': HTTP {exc.code}")


def find_open_issue(api_base: str, token: str, title: str):
    query = urllib.parse.urlencode({"state": "open", "labels": "ci-failure", "per_page": 100})
    issues = github_request("GET", f"{api_base}/issues?{query}", token)
    for issue in issues:
        if issue.get("title") == title and "pull_request" not in issue:
            return issue
    return None


def fetch_failed_job_details(api_base: str, token: str, run_id: str) -> list[dict]:
    if not run_id:
        return []
    try:
        jobs_resp = github_request("GET", f"{api_base}/actions/runs/{run_id}/jobs?per_page=50", token)
    except urllib.error.HTTPError as exc:
        print(f"[WARN] Falha ao consultar jobs do run {run_id}: HTTP {exc.code}")
        return []

    details = []
    for job in jobs_resp.get("jobs") or []:
        if job.get("conclusion") not in ("failure", "timed_out"):
            continue
        failed_steps = [
            s.get("name", "unknown")
            for s in (job.get("steps") or [])
            if s.get("conclusion") == "failure"
        ]
        errors = []
        job_id = job.get("id")
        if job_id:
            try:
                annotations = github_request("GET", f"{api_base}/check-runs/{job_id}/annotations", token)
                for ann in annotations:
                    if ann.get("annotation_level") == "failure" and ann.get("message"):
                        msg = ann["message"].strip()
                        if msg not in errors:
                            errors.append(msg)
            except urllib.error.HTTPError:
                pass
        details.append({
            "name": job.get("name", "unknown"),
            "html_url": job.get("html_url", ""),
            "failed_steps": failed_steps or ["(ver log do job)"],
            "errors": errors or ["Consulte os logs completos do job no GitHub Actions."],
        })
    return details


def build_failure_body(service: str, job_results: dict[str, str], failed_details: list[dict]) -> str:
    sha = os.getenv("GITHUB_SHA", "local")[:7]
    branch = os.getenv("GITHUB_REF_NAME", "master")
    repo = os.getenv("GITHUB_REPOSITORY", "")
    server = os.getenv("GITHUB_SERVER_URL", "https://github.com")
    run_id = os.getenv("GITHUB_RUN_ID", "")
    run_url = f"{server}/{repo}/actions/runs/{run_id}" if repo and run_id else "N/A"

    lines = [
        f"## ❌ Falha na Pipeline CI/CD — `{service}`",
        "",
        f"- **Branch / Commit:** `{branch}` (`{sha}`)",
        f"- **Execução:** {run_url}",
        "",
        "### Status dos Estágios",
        "",
        "| Estágio | Status |",
        "| :--- | :---: |",
    ]
    for stage, result in job_results.items():
        icon = {"success": "✅", "failure": "❌", "skipped": "⏭️", "cancelled": "🚫"}.get(result, "⚠️")
        lines.append(f"| `{stage}` | {icon} `{result}` |")

    if failed_details:
        lines.extend(["", "### Detalhes do Erro"])
        for job in failed_details:
            link = f"[{job['name']}]({job['html_url']})" if job["html_url"] else f"`{job['name']}`"
            steps_str = ", ".join(f"`{s}`" for s in job["failed_steps"])
            lines.append(f"\n- **Job:** {link}")
            lines.append(f"- **Step(s) com falha:** {steps_str}")
            lines.append("- **Mensagens reportadas:**")
            for err in job["errors"][:5]:
                lines.append(f"  > {err}")

    lines.append(
        "\n> Esta issue é gerenciada automaticamente pela pipeline e será fechada assim que uma nova execução passar com sucesso."
    )
    return "\n".join(lines)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--service", required=True)
    parser.add_argument("--needs-json", required=True, help="JSON map from GitHub Actions toJSON(needs)")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    needs_data = json.loads(args.needs_json)
    job_results = {k: (v.get("result") if isinstance(v, dict) else str(v)) for k, v in needs_data.items()}
    has_failure = any(res in ("failure", "timed_out") for res in job_results.values())
    all_passed = not has_failure and all(res in ("success", "skipped") for res in job_results.values())

    title = f"[CI/CD] Falha na pipeline - {args.service}"

    if args.dry_run:
        print(f"[DRY-RUN] Title: {title} | has_failure={has_failure} | all_passed={all_passed}")
        if has_failure:
            print(build_failure_body(args.service, job_results, [{
                "name": "pipeline / 4. Docker Build, Container Scan, DAST & Push ECR",
                "html_url": "https://github.com/T0LED0/fiap/actions/runs/48203553403/job/147962358432",
                "failed_steps": ["Configure AWS credentials via OIDC"],
                "errors": ["Credentials could not be loaded, please check your action inputs"],
            }]))
        return 0

    token = os.getenv("GITHUB_TOKEN", "")
    repo = os.getenv("GITHUB_REPOSITORY", "")
    run_id = os.getenv("GITHUB_RUN_ID", "")
    if not token or not repo:
        print("[INFO] GITHUB_TOKEN ou GITHUB_REPOSITORY ausentes — pulando sincronização de Issue.")
        return 0

    api_base = f"https://api.github.com/repos/{repo}"
    ensure_label(api_base, token, "ci-failure", "b60205")
    ensure_label(api_base, token, "bug", "d73a4a")

    existing = find_open_issue(api_base, token, title)

    if has_failure:
        failed_details = fetch_failed_job_details(api_base, token, run_id)
        body = build_failure_body(args.service, job_results, failed_details)
        if existing:
            num = existing["number"]
            github_request("PATCH", f"{api_base}/issues/{num}", token, {"body": body})
            sha = os.getenv("GITHUB_SHA", "local")[:7]
            server = os.getenv("GITHUB_SERVER_URL", "https://github.com")
            run_url = f"{server}/{repo}/actions/runs/{run_id}"
            github_request("POST", f"{api_base}/issues/{num}/comments", token, {
                "body": f"🔄 Nova falha registrada no commit `{sha}` ({run_url}). A descrição da issue foi atualizada com os detalhes mais recentes.",
            })
            print(f"[Pipeline Issue] Issue existente #{num} atualizada.")
        else:
            created = github_request("POST", f"{api_base}/issues", token, {
                "title": title,
                "body": body,
                "labels": ["ci-failure", "bug"],
            })
            print(f"[Pipeline Issue] Nova issue #{created.get('number')} criada para falha em {args.service}.")
    elif all_passed and existing:
        num = existing["number"]
        sha = os.getenv("GITHUB_SHA", "local")[:7]
        server = os.getenv("GITHUB_SERVER_URL", "https://github.com")
        run_url = f"{server}/{repo}/actions/runs/{run_id}"
        github_request("POST", f"{api_base}/issues/{num}/comments", token, {
            "body": f"✅ Pipeline de `{args.service}` passou com sucesso no commit `{sha}` ({run_url}). Fechando issue automaticamente.",
        })
        github_request("PATCH", f"{api_base}/issues/{num}", token, {"state": "closed"})
        print(f"[Pipeline Issue] Issue #{num} fechada automaticamente após sucesso da pipeline.")
    else:
        print(f"[Pipeline Issue] Pipeline de {args.service} saudável e sem issue aberta.")

    return 0


if __name__ == "__main__":
    sys.exit(main())
