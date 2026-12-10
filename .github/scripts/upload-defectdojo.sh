#!/usr/bin/env bash
set -euo pipefail

SCAN_TYPE=""
REPORT_FILE=""
PRODUCT=""
ENGAGEMENT="CI-CD-${GITHUB_REF_NAME:-master}"
TEST_TITLE=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --scan-type)   SCAN_TYPE="$2"; shift 2 ;;
    --file)        REPORT_FILE="$2"; shift 2 ;;
    --product)     PRODUCT="$2"; shift 2 ;;
    --engagement)  ENGAGEMENT="$2"; shift 2 ;;
    --test-title)  TEST_TITLE="$2"; shift 2 ;;
    *)
      echo "[ERROR] Argumento desconhecido: $1" >&2
      exit 1
      ;;
  esac
done

if [[ -z "${DEFECTDOJO_URL:-}" || -z "${DEFECTDOJO_API_KEY:-}" ]]; then
  echo "[INFO] DEFECTDOJO_URL ou DEFECTDOJO_API_KEY não configurados — pulando envio do relatório '${SCAN_TYPE}'."
  exit 0
fi

if [[ -z "$SCAN_TYPE" || -z "$REPORT_FILE" || -z "$PRODUCT" ]]; then
  echo "[ERROR] --scan-type, --file e --product são obrigatórios." >&2
  exit 1
fi

if [[ ! -s "$REPORT_FILE" ]]; then
  echo "[WARN] Relatório não encontrado ou vazio (${REPORT_FILE}) — pulando upload para o DefectDojo."
  exit 0
fi

API_URL="${DEFECTDOJO_URL%/}/api/v2/import-scan/"
TEST_TITLE="${TEST_TITLE:-${SCAN_TYPE} - ${PRODUCT}}"
TODAY="$(date -u +%Y-%m-%d)"

echo "[DefectDojo] Enviando '${SCAN_TYPE}' (${REPORT_FILE}) -> Produto: ${PRODUCT} | Engagement: ${ENGAGEMENT}"

CURL_EXIT=0
HTTP_CODE="$(curl -sS --connect-timeout 10 --max-time 30 --retry 2 --retry-delay 5 \
  -o /tmp/dd_response.json -w "%{http_code}" \
  -X POST "${API_URL}" \
  -H "Authorization: Token ${DEFECTDOJO_API_KEY}" \
  -H "Accept: application/json" \
  -F "scan_date=${TODAY}" \
  -F "scan_type=${SCAN_TYPE}" \
  -F "product_type_name=ToggleMaster" \
  -F "product_name=${PRODUCT}" \
  -F "engagement_name=${ENGAGEMENT}" \
  -F "test_title=${TEST_TITLE}" \
  -F "auto_create_context=true" \
  -F "active=true" \
  -F "verified=false" \
  -F "close_old_findings=true" \
  -F "deduplication_on_engagement=true" \
  -F "commit_hash=${GITHUB_SHA:-local}" \
  -F "branch_tag=${GITHUB_REF_NAME:-master}" \
  -F "build_id=${GITHUB_RUN_ID:-0}" \
  -F "file=@${REPORT_FILE}")" || CURL_EXIT=$?

if [[ "$CURL_EXIT" -ne 0 || -z "$HTTP_CODE" || "$HTTP_CODE" == "000" ]]; then
  echo "[WARN] DefectDojo inacessível em ${DEFECTDOJO_URL} (curl exit=${CURL_EXIT}) — ambiente EKS pode ainda não estar provisionado; pulando envio sem bloquear o pipeline."
  if [[ "${DEFECTDOJO_STRICT:-false}" == "true" ]]; then
    exit 1
  fi
  exit 0
fi

if [[ "$HTTP_CODE" -ge 200 && "$HTTP_CODE" -lt 300 ]]; then
  echo "[DefectDojo] Upload concluído com sucesso (HTTP ${HTTP_CODE})."
else
  echo "[WARN] Falha ao enviar relatório para o DefectDojo (HTTP ${HTTP_CODE}):"
  head -c 500 /tmp/dd_response.json || true
  echo ""
  if [[ "${DEFECTDOJO_STRICT:-false}" == "true" ]]; then
    exit 1
  fi
fi
