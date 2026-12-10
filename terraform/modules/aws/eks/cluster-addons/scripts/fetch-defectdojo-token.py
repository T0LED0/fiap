#!/usr/bin/env python3
"""Terraform external data source: fetch DefectDojo API v2 token via /api/v2/api-token-auth/."""

import json
import os
import sys
import time
import urllib.error
import urllib.request


def main() -> int:
    query = json.loads(sys.stdin.read() or "{}")
    if os.environ.get("SKIP_DEFECTDOJO_TOKEN_FETCH", "").strip().lower() == "true":
        print(json.dumps({"token": ""}))
        return 0

    base_url = (query.get("url") or "").strip().rstrip("/")
    username = (query.get("username") or "admin").strip()
    password = query.get("password") or ""
    max_attempts = int(query.get("max_attempts") or "40")
    sleep_seconds = int(query.get("sleep_seconds") or "10")

    if not base_url or base_url in ("http://", "https://") or not password:
        print(json.dumps({"token": ""}))
        return 0

    endpoint = f"{base_url}/api/v2/api-token-auth/"
    payload = json.dumps({"username": username, "password": password}).encode("utf-8")
    headers = {"Content-Type": "application/json", "Accept": "application/json"}

    last_error = ""
    for attempt in range(1, max_attempts + 1):
        try:
            req = urllib.request.Request(endpoint, data=payload, headers=headers, method="POST")
            with urllib.request.urlopen(req, timeout=15) as resp:
                body = json.loads(resp.read().decode("utf-8"))
                token = body.get("token", "")
                if token:
                    print(json.dumps({"token": token}))
                    return 0
                last_error = "Empty token in API response"
        except (urllib.error.URLError, urllib.error.HTTPError, TimeoutError, json.JSONDecodeError) as exc:
            last_error = str(exc)

        if attempt < max_attempts:
            time.sleep(sleep_seconds)

    sys.stderr.write(f"Failed to retrieve DefectDojo API token from {endpoint}: {last_error}\n")
    return 1


if __name__ == "__main__":
    sys.exit(main())
