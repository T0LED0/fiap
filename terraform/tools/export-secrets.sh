#!/usr/bin/env bash
# =============================================================================
# export-secrets.sh — Exporta acessos, rotas e credenciais do cluster para ./secrets
# =============================================================================
# Uso:
#   ./export-secrets.sh                     # padrão: -e fiap -s fase3
#   ./export-secrets.sh -e fiap -s fase3
# =============================================================================

set -euo pipefail

BLUE=$'\033[0;34m'; GREEN=$'\033[0;32m'; YELLOW=$'\033[1;33m'; RED=$'\033[0;31m'; RESET=$'\033[0m'
info()    { echo -e "${BLUE}[INFO]${RESET}  $*"; }
success() { echo -e "${GREEN}[OK]${RESET}    $*"; }
warn()    { echo -e "${YELLOW}[WARN]${RESET}  $*"; }
error()   { echo -e "${RED}[ERROR]${RESET} $*" >&2; exit 1; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
SITE_DIR="$(cd "${SCRIPT_DIR}/../site" && pwd)"
ENV_DIR="${SITE_DIR}/aws"
SECRETS_FILE="${REPO_ROOT}/secrets"

ENVIRONMENT="fiap"
STAGE="fase3"
DEFAULT_REGION="us-east-2"

while [[ $# -gt 0 ]]; do
  case "$1" in
    -e|--environment) ENVIRONMENT="$2"; shift 2 ;;
    -s|--stage)       STAGE="$2";       shift 2 ;;
    -h|--help)
      echo "Uso: $(basename "$0") [-e <env>] [-s <stage>]"
      exit 0
      ;;
    *) error "Opção desconhecida: $1" ;;
  esac
done

# Carrega .envrc se credenciais ainda não estiverem no ambiente
if [[ -z "${AWS_ACCESS_KEY_ID:-}" ]]; then
  source_up_if_exists() { :; }
  # shellcheck disable=SC1090
  [[ -f "${SITE_DIR}/.envrc" ]] && source "${SITE_DIR}/.envrc"
  # shellcheck disable=SC1090
  [[ -f "${ENV_DIR}/${ENVIRONMENT}/.envrc" ]] && source "${ENV_DIR}/${ENVIRONMENT}/.envrc"
fi

REGION="${AWS_DEFAULT_REGION:-$DEFAULT_REGION}"
CLUSTER_NAME="${EKS_CLUSTER_NAME:-aws-${ENVIRONMENT}-${STAGE}}"
KUBECONFIG_FILE="${HOME}/.kube/${CLUSTER_NAME}"

# Atualiza kubeconfig dedicado para o cluster
mkdir -p "${HOME}/.kube"
chmod 700 "${HOME}/.kube"
rm -f "$KUBECONFIG_FILE"
aws eks update-kubeconfig \
  --name "$CLUSTER_NAME" \
  --alias "$CLUSTER_NAME" \
  --region "$REGION" \
  --kubeconfig "$KUBECONFIG_FILE" >/dev/null 2>&1 \
  || warn "Não foi possível atualizar kubeconfig em ${KUBECONFIG_FILE}."
[[ -f "$KUBECONFIG_FILE" ]] && chmod 600 "$KUBECONFIG_FILE"

kctl() {
  kubectl --kubeconfig "$KUBECONFIG_FILE" "$@" 2>/dev/null || true
}

ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text 2>/dev/null || echo 'N/A')"

# Load Balancer (Traefik)
LB_HOST="$(kctl get svc traefik -n traefik -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')"
if [[ -z "$LB_HOST" ]]; then
  LB_HOST="$(kctl get ingress togglemaster-ingress -n togglemaster -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')"
fi

# ArgoCD
ARGOCD_URL="${LB_HOST:+http://${LB_HOST}/argocd}"
ARGOCD_PASS="$(kctl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d 2>/dev/null || true)"

# DefectDojo
DD_LB_HOST="$(kctl get svc defectdojo-django -n defectdojo -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')"
if [[ -n "$DD_LB_HOST" ]]; then
  DD_URL="http://${DD_LB_HOST}"
elif [[ -n "$LB_HOST" ]]; then
  DD_URL="http://${LB_HOST}/defectdojo"
else
  DD_URL=""
fi
DD_PASS="$(kctl -n defectdojo get secret defectdojo -o jsonpath='{.data.DD_ADMIN_PASSWORD}' | base64 -d 2>/dev/null || true)"

DD_TOKEN=""
if [[ -n "$DD_URL" && -n "$DD_PASS" ]]; then
  DD_TOKEN="$(python3 - "$DD_URL" "$DD_PASS" <<'PYEOF'
import json, sys, urllib.request
url = sys.argv[1].rstrip("/") + "/api/v2/api-token-auth/"
payload = json.dumps({"username": "admin", "password": sys.argv[2]}).encode("utf-8")
req = urllib.request.Request(url, data=payload, headers={"Content-Type": "application/json"}, method="POST")
try:
    with urllib.request.urlopen(req, timeout=10) as resp:
        print(json.loads(resp.read().decode("utf-8")).get("token", ""))
except Exception:
    pass
PYEOF
  )"
fi

# AWS Secrets Manager
SM_NAME="${ENVIRONMENT}-${STAGE}-togglemaster-secrets"
SM_JSON="$(aws secretsmanager get-secret-value --secret-id "$SM_NAME" --region "$REGION" --query SecretString --output text 2>/dev/null || echo '{}')"

json_field() {
  python3 -c 'import json,sys; print(json.loads(sys.argv[1] or "{}").get(sys.argv[2], ""))' "$SM_JSON" "$1" 2>/dev/null || true
}

MASTER_KEY="$(json_field MASTER_KEY)"
SERVICE_API_KEY="$(json_field SERVICE_API_KEY)"
DB_AUTH="$(json_field DATABASE_URL_AUTH)"
DB_FLAGS="$(json_field DATABASE_URL_FLAGS)"
DB_TARGETING="$(json_field DATABASE_URL_TARGETING)"
REDIS_URL="$(json_field REDIS_URL)"

SQS_URL="$(kctl -n togglemaster get configmap togglemaster-config -o jsonpath='{.data.AWS_SQS_URL}')"
DDB_TABLE="$(kctl -n togglemaster get configmap togglemaster-config -o jsonpath='{.data.AWS_DYNAMODB_TABLE}')"

# GitHub OIDC
GH_REPO="${GITHUB_REPOSITORY:-T0LED0/fiap}"
GH_BRANCH="${GITHUB_BRANCH:-master}"
OIDC_ROLE_ARN="$(aws iam get-role --role-name "${ENVIRONMENT}-${STAGE}-github-actions-ecr-role" --query 'Role.Arn' --output text 2>/dev/null || true)"
[[ "$OIDC_ROLE_ARN" == "None" || "$OIDC_ROLE_ARN" == "null" ]] && OIDC_ROLE_ARN=""

umask 077
cat > "$SECRETS_FILE" <<EOF
# =============================================================================
# ToggleMaster — Dados de Acesso Provisionados (${ENVIRONMENT}/${STAGE})
# Gerado por export-secrets.sh em $(date -u '+%Y-%m-%d %H:%M:%S UTC')
# ATENCAO: arquivo ignorado pelo Git (.gitignore: /secrets) — NAO COMMITAR
# =============================================================================

[AMBIENTE AWS & EKS]
AWS_ACCOUNT_ID=${ACCOUNT_ID}
AWS_REGION=${REGION}
EKS_CLUSTER_NAME=${CLUSTER_NAME}
KUBECONFIG=${KUBECONFIG_FILE}
SECRETS_MANAGER_VAULT=${SM_NAME}

[LOAD BALANCER UNICO (TRAEFIK NLB)]
TRAEFIK_BASE_URL=${LB_HOST:+http://${LB_HOST}}

[ARGOCD (GITOPS)]
ARGOCD_URL=${ARGOCD_URL}
ARGOCD_USER=admin
ARGOCD_PASSWORD=${ARGOCD_PASS}

[OWASP DEFECTDOJO (DEVSECOPS)]
DEFECTDOJO_URL=${DD_URL}
DEFECTDOJO_SWAGGER_URL=${DD_URL:+${DD_URL}/api/v2/oa3/swagger-ui/}
DEFECTDOJO_USER=admin
DEFECTDOJO_PASSWORD=${DD_PASS}
DEFECTDOJO_API_TOKEN=${DD_TOKEN}

[APLICACOES TOGGLEMASTER (ROTAS VIA TRAEFIK)]
AUTH_SERVICE_BASE_URL=${LB_HOST:+http://${LB_HOST}/auth-service}
AUTH_SERVICE_HEALTH=${LB_HOST:+http://${LB_HOST}/auth-service/health}
AUTH_ADMIN_KEYS_URL=${LB_HOST:+http://${LB_HOST}/admin/keys}
AUTH_VALIDATE_URL=${LB_HOST:+http://${LB_HOST}/validate}
FLAG_SERVICE_BASE_URL=${LB_HOST:+http://${LB_HOST}/flag-service}
FLAG_SERVICE_HEALTH=${LB_HOST:+http://${LB_HOST}/flag-service/health}
FLAGS_API_URL=${LB_HOST:+http://${LB_HOST}/flags}
TARGETING_SERVICE_BASE_URL=${LB_HOST:+http://${LB_HOST}/targeting-service}
TARGETING_SERVICE_HEALTH=${LB_HOST:+http://${LB_HOST}/targeting-service/health}
RULES_API_URL=${LB_HOST:+http://${LB_HOST}/rules}
EVALUATION_SERVICE_BASE_URL=${LB_HOST:+http://${LB_HOST}/evaluation-service}
EVALUATION_SERVICE_HEALTH=${LB_HOST:+http://${LB_HOST}/evaluation-service/health}
EVALUATE_API_URL=${LB_HOST:+http://${LB_HOST}/evaluate}
ANALYTICS_SERVICE_BASE_URL=${LB_HOST:+http://${LB_HOST}/analytics-service}
ANALYTICS_SERVICE_HEALTH=${LB_HOST:+http://${LB_HOST}/analytics-service/health}

[GITHUB ACTIONS (OIDC & SECRETS SINCRONIZADOS)]
GITHUB_REPOSITORY=${GH_REPO}
GITHUB_BRANCH=${GH_BRANCH}
AWS_ROLE_TO_ASSUME=${OIDC_ROLE_ARN}

[CREDENCIAIS DAS APLICACOES (AWS SECRETS MANAGER)]
MASTER_KEY=${MASTER_KEY}
SERVICE_API_KEY=${SERVICE_API_KEY}

[DATA STORES AWS]
DATABASE_URL_AUTH=${DB_AUTH}
DATABASE_URL_FLAGS=${DB_FLAGS}
DATABASE_URL_TARGETING=${DB_TARGETING}
REDIS_URL=${REDIS_URL}
AWS_SQS_URL=${SQS_URL}
AWS_DYNAMODB_TABLE=${DDB_TABLE}
EOF

chmod 600 "$SECRETS_FILE"
success "Acessos exportados para: ${SECRETS_FILE} (chmod 600)"
