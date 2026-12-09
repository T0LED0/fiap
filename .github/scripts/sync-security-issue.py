#!/usr/bin/env python3
"""Parse DevSecOps scan reports and create/update/close a consolidated GitHub Issue."""

import argparse
import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET
from pathlib import Path


def parse_trivy(path: Path, label: str) -> list[dict]:
    if not path.is_file() or path.stat().st_size == 0:
        return []
    data = json.loads(path.read_text(encoding="utf-8"))
    findings = []
    for result in data.get("Results") or []:
        target = result.get("Target", "")
        for vuln in result.get("Vulnerabilities") or []:
            sev = (vuln.get("Severity") or "UNKNOWN").upper()
            fixed_version = (vuln.get("FixedVersion") or "").strip()
            if sev not in ("CRITICAL", "HIGH") or not fixed_version:
                continue
            findings.append({
                "tool": label,
                "severity": sev,
                "id": vuln.get("VulnerabilityID", "N/A"),
                "location": f"{target} ({vuln.get('PkgName', '')}@{vuln.get('InstalledVersion', '')})",
                "summary": (vuln.get("Title") or vuln.get("Description") or "")[:140],
                "fix": fixed_version,
            })
        for secret in result.get("Secrets") or []:
            findings.append({
                "tool": f"{label} (Secret)",
                "severity": (secret.get("Severity") or "CRITICAL").upper(),
                "id": secret.get("RuleID", "SECRET"),
                "location": f"{target}:{secret.get('StartLine', '')}",
                "summary": (secret.get("Title") or "Exposed secret detected")[:140],
                "fix": "Remove secret from repository and rotate credential",
            })
    return findings


def parse_gosec(path: Path) -> list[dict]:
    if not path.is_file() or path.stat().st_size == 0:
        return []
    data = json.loads(path.read_text(encoding="utf-8"))
    findings = []
    for issue in data.get("Issues") or []:
        findings.append({
            "tool": "Gosec (SAST)",
            "severity": (issue.get("severity") or "HIGH").upper(),
            "id": issue.get("rule_id", "GOSEC"),
            "location": f"{issue.get('file', '')}:{issue.get('line', '')}",
            "summary": (issue.get("details") or "")[:140],
            "fix": "Review Go security rule",
        })
    return findings


def parse_bandit(path: Path) -> list[dict]:
    if not path.is_file() or path.stat().st_size == 0:
        return []
    data = json.loads(path.read_text(encoding="utf-8"))
    findings = []
    for item in data.get("results") or []:
        findings.append({
            "tool": "Bandit (SAST)",
            "severity": (item.get("issue_severity") or "HIGH").upper(),
            "id": item.get("test_id", "BANDIT"),
            "location": f"{item.get('filename', '')}:{item.get('line_number', '')}",
            "summary": (item.get("issue_text") or "")[:140],
            "fix": "Review Python security rule",
        })
    return findings


def parse_semgrep(path: Path) -> list[dict]:
    if not path.is_file() or path.stat().st_size == 0:
        return []
    data = json.loads(path.read_text(encoding="utf-8"))
    sev_map = {"ERROR": "HIGH", "WARNING": "MEDIUM", "INFO": "LOW"}
    findings = []
    for item in data.get("results") or []:
        extra = item.get("extra") or {}
        sev = sev_map.get((extra.get("severity") or "WARNING").upper(), "MEDIUM")
        if sev not in ("CRITICAL", "HIGH"):
            continue
        start = (item.get("start") or {}).get("line", "")
        findings.append({
            "tool": "Semgrep (OWASP Top 10)",
            "severity": sev,
            "id": item.get("check_id", "SEMGREP"),
            "location": f"{item.get('path', '')}:{start}",
            "summary": (extra.get("message") or "")[:140],
            "fix": "Remediate OWASP Top 10 pattern",
        })
    return findings


def parse_dependency_check(path: Path) -> list[dict]:
    if not path.is_file() or path.stat().st_size == 0:
        return []
    data = json.loads(path.read_text(encoding="utf-8"))
    findings = []
    for dep in data.get("dependencies") or []:
        fname = dep.get("fileName", "")
        for vuln in dep.get("vulnerabilities") or []:
            sev = (vuln.get("severity") or "UNKNOWN").upper()
            if sev not in ("CRITICAL", "HIGH"):
                continue
            findings.append({
                "tool": "OWASP Dependency-Check",
                "severity": sev,
                "id": vuln.get("name", "CVE"),
                "location": fname,
                "summary": (vuln.get("description") or "")[:140],
                "fix": "Upgrade vulnerable dependency",
            })
    return findings


def parse_zap_xml(path: Path) -> list[dict]:
    if not path.is_file() or path.stat().st_size == 0:
        return []
    tree = ET.parse(path)
    root = tree.getroot()
    risk_map = {"3": "HIGH", "2": "MEDIUM", "1": "LOW", "0": "INFO"}
    findings = []
    seen = set()
    for alert in root.findall(".//alertitem"):
        riskcode = (alert.findtext("riskcode") or "0").strip()
        if riskcode not in ("2", "3"):
            continue
        name = (alert.findtext("alert") or alert.findtext("name") or "ZAP Alert").strip()
        plugin_id = (alert.findtext("pluginid") or "ZAP").strip()
        key = (plugin_id, name)
        if key in seen:
            continue
        seen.add(key)
        count = (alert.findtext("count") or "1").strip()
        findings.append({
            "tool": "OWASP ZAP (DAST)",
            "severity": risk_map.get(riskcode, "MEDIUM"),
            "id": f"ZAP-{plugin_id}",
            "location": f"{count} occurrence(s)",
            "summary": name[:140],
            "fix": "Harden HTTP response/endpoint per OWASP ZAP recommendation",
        })
    return findings


def collect_findings(reports_dir: Path) -> list[dict]:
    findings = []
    findings.extend(parse_trivy(reports_dir / "trivy-fs.json", "Trivy FS (SCA)"))
    findings.extend(parse_trivy(reports_dir / "trivy-image.json", "Trivy Image"))
    findings.extend(parse_gosec(reports_dir / "gosec.json"))
    findings.extend(parse_bandit(reports_dir / "bandit.json"))
    findings.extend(parse_semgrep(reports_dir / "semgrep.json"))
    findings.extend(parse_dependency_check(reports_dir / "dependency-check" / "dependency-check-report.json"))
    findings.extend(parse_zap_xml(reports_dir / "zap-dast.xml"))

    order = {"CRITICAL": 0, "HIGH": 1, "MEDIUM": 2, "LOW": 3}
    findings.sort(key=lambda f: (order.get(f["severity"], 9), f["tool"], f["id"]))
    return findings


def build_issue_body(service: str, stage: str, findings: list[dict]) -> str:
    sha = os.getenv("GITHUB_SHA", "local")[:7]
    branch = os.getenv("GITHUB_REF_NAME", "master")
    repo = os.getenv("GITHUB_REPOSITORY", "")
    server = os.getenv("GITHUB_SERVER_URL", "https://github.com")
    run_id = os.getenv("GITHUB_RUN_ID", "")
    run_url = f"{server}/{repo}/actions/runs/{run_id}" if repo and run_id else "N/A"
    dd_url = os.getenv("DEFECTDOJO_URL", "").rstrip("/")

    counts = {}
    for item in findings:
        counts[item["severity"]] = counts.get(item["severity"], 0) + 1

    summary_parts = [f"**{sev}**: {counts[sev]}" for sev in ("CRITICAL", "HIGH", "MEDIUM") if sev in counts]
    lines = [
        f"## Relatório Automático de Segurança — `{service}` (`{stage}`)",
        "",
        f"- **Branch / Commit:** `{branch}` (`{sha}`)",
        f"- **Pipeline Run:** {run_url}",
        f"- **Resumo:** {', '.join(summary_parts)} (Total: {len(findings)})",
    ]
    if dd_url:
        lines.append(f"- **OWASP DefectDojo:** {dd_url}")
    lines.extend([
        "",
        "| Severidade | Ferramenta | ID | Local / Pacote | Correção / Nota |",
        "| :---: | :--- | :--- | :--- | :--- |",
    ])
    for item in findings[:30]:
        loc = item["location"].replace("|", "/")
        fix = item["fix"].replace("|", "/")
        lines.append(f"| `{item['severity']}` | {item['tool']} | `{item['id']}` | `{loc}` | {fix} |")
    if len(findings) > 30:
        lines.append(f"\n*... e mais {len(findings) - 30} achado(s). Consulte os Artifacts da pipeline ou o DefectDojo.*")
    lines.append("\n> Esta issue é gerenciada automaticamente pelo pipeline DevSecOps e será fechada assim que o scan passar sem alertas.")
    return "\n".join(lines)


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
    query = urllib.parse.urlencode({"state": "open", "labels": "security", "per_page": 100})
    issues = github_request("GET", f"{api_base}/issues?{query}", token)
    for issue in issues:
        if issue.get("title") == title and "pull_request" not in issue:
            return issue
    return None


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--service", required=True)
    parser.add_argument("--stage", required=True)
    parser.add_argument("--reports-dir", default="reports")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    findings = collect_findings(Path(args.reports_dir))
    title = f"[Security][{args.stage}] Vulnerabilidades em {args.service}"

    if args.dry_run:
        print(f"[DRY-RUN] Title: {title} | Findings: {len(findings)}")
        if findings:
            print(build_issue_body(args.service, args.stage, findings))
        return 0

    token = os.getenv("GITHUB_TOKEN", "")
    repo = os.getenv("GITHUB_REPOSITORY", "")
    if not token or not repo:
        print("[INFO] GITHUB_TOKEN ou GITHUB_REPOSITORY ausentes — pulando sincronização de Issue.")
        return 0

    api_base = f"https://api.github.com/repos/{repo}"
    ensure_label(api_base, token, "security", "d73a4a")
    ensure_label(api_base, token, "devsecops", "0e8a16")

    existing = find_open_issue(api_base, token, title)

    if findings:
        body = build_issue_body(args.service, args.stage, findings)
        if existing:
            num = existing["number"]
            github_request("PATCH", f"{api_base}/issues/{num}", token, {"body": body})
            print(f"[Security Issue] Issue existente #{num} atualizada com {len(findings)} achado(s).")
        else:
            created = github_request("POST", f"{api_base}/issues", token, {
                "title": title,
                "body": body,
                "labels": ["security", "devsecops"],
            })
            print(f"[Security Issue] Nova issue #{created.get('number')} criada com {len(findings)} achado(s).")
    elif existing:
        num = existing["number"]
        sha = os.getenv("GITHUB_SHA", "local")[:7]
        github_request("POST", f"{api_base}/issues/{num}/comments", token, {
            "body": f"✅ Nenhuma vulnerabilidade bloqueante/alta detectada no commit `{sha}`. Fechando issue automaticamente.",
        })
        github_request("PATCH", f"{api_base}/issues/{num}", token, {"state": "closed"})
        print(f"[Security Issue] Issue #{num} fechada automaticamente após correção.")
    else:
        print(f"[Security Issue] 0 achados em {args.service} ({args.stage}) e nenhuma issue aberta.")

    return 0


if __name__ == "__main__":
    sys.exit(main())
