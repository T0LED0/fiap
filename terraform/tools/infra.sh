#!/usr/bin/env bash
# =============================================================================
# infra.sh — Orquestrador de infraestrutura via Terragrunt (plan / apply / destroy)
# =============================================================================
# Executa 'terragrunt run --all <comando>' no ambiente e módulo desejados.
# Carrega automaticamente as credenciais AWS do .envrc correspondente.
#
# Uso:
#   ./infra.sh [OPÇÕES]
#
# Exemplos:
#   ./infra.sh                            # menu interativo
#   ./infra.sh -e fiap -s fase3 -c plan   # plan no ambiente fase3
# =============================================================================

set -euo pipefail

# ---------------------------------------------------------------------------
# Cores e helpers de output
# ---------------------------------------------------------------------------
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
BLUE='\033[0;34m'; CYAN='\033[0;36m'; BOLD='\033[1m'; RESET='\033[0m'

info()    { echo -e "${BLUE}[INFO]${RESET}  $*"; }
success() { echo -e "${GREEN}[OK]${RESET}    $*"; }
warn()    { echo -e "${YELLOW}[WARN]${RESET}  $*"; }
error()   { echo -e "${RED}[ERROR]${RESET} $*" >&2; exit 1; }
header()  { echo -e "\n${BOLD}${BLUE}════════════════════════════════════════${RESET}"; \
            echo -e "${BOLD}${BLUE}  $*${RESET}"; \
            echo -e "${BOLD}${BLUE}════════════════════════════════════════${RESET}"; }
divider() { echo -e "${CYAN}────────────────────────────────────────${RESET}"; }

# ---------------------------------------------------------------------------
# Diretórios base
# ---------------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TERRAFORM_DIR="${SCRIPT_DIR}/.."
REPO_ROOT="$(cd "${TERRAFORM_DIR}/.." && pwd)"
SITE_DIR="${TERRAFORM_DIR}/site"
ENV_DIR="${SITE_DIR}/aws"

# ---------------------------------------------------------------------------
# Defaults
# ---------------------------------------------------------------------------
ENVIRONMENT=""          # ex: fiap
STAGE=""                # ex: fase3 | hml | prd
COMMAND=""              # plan | apply | destroy
MODULES=()              # filtros opcionais de módulo (ex: rds, eks)
EXTRA_ARGS=()           # argumentos extras passados ao terragrunt
AUTO_APPROVE=false
NON_INTERACTIVE=false
REMOVE_DEFAULT_VPC=false
DEFAULT_REGION="us-east-2"

# ---------------------------------------------------------------------------
# Ajuda
# ---------------------------------------------------------------------------
usage() {
  cat <<EOF

${BOLD}Uso:${RESET}
  $(basename "$0") [OPÇÕES]

${BOLD}Opções:${RESET}
  -e, --environment  <env>    Ambiente (ex: fiap)             [obrigatório]
  -s, --stage        <stage>  Stage (fase3 | hml | prd)       [obrigatório]
  -c, --command      <cmd>    Comando terragrunt              [obrigatório]
                              Valores aceitos: plan | apply | destroy
      --auto-approve          Passa --non-interactive e
                              -auto-approve ao OpenTofu (apply/destroy)
  -y, --yes                   Alias de --auto-approve
  -m, --module <mod>          Filtra um módulo (repetível)
      --remove-default-vpc    Oferece remoção da VPC Default (somente apply)
  -h, --help                  Exibe esta ajuda

${BOLD}Exemplos:${RESET}
  $(basename "$0") -e fiap -s fase3 -c plan
  $(basename "$0") -e fiap -s fase3 -c apply --auto-approve
  $(basename "$0") -e fiap -s fase3 -c destroy -y

EOF
}

# ---------------------------------------------------------------------------
# Parse de argumentos
# ---------------------------------------------------------------------------
parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      -e|--environment|-s|--stage|-c|--command|-m|--module|--filter)
        if [[ $# -lt 2 ]]; then error "A opção $1 requer um valor."; fi ;;
    esac
    case "$1" in
      -e|--environment) ENVIRONMENT="$2"; shift 2 ;;
      -s|--stage)       STAGE="$2";       shift 2 ;;
      -c|--command)     COMMAND="$2";     shift 2 ;;
      -m|--module|--filter) MODULES+=("$2"); shift 2 ;;
      --remove-default-vpc) REMOVE_DEFAULT_VPC=true; shift ;;
      --auto-approve|-y|--yes) AUTO_APPROVE=true; shift ;;
      -h|--help)        usage; exit 0 ;;
      --) shift; EXTRA_ARGS+=("$@"); break ;;
      -*) warn "Opção desconhecida: $1 (ignorada)"; shift ;;
      *)  EXTRA_ARGS+=("$1"); shift ;;
    esac
  done
}

# ---------------------------------------------------------------------------
# Menu interativo para selecionar ambiente, stage e comando
# ---------------------------------------------------------------------------
interactive_menu() {
  echo ""
  echo -e "${BOLD}${CYAN}  Terragrunt — Seleção de Ambiente${RESET}"
  divider

  # ── Ambiente ──────────────────────────────────────────────────────────────
  if [[ -z "$ENVIRONMENT" ]]; then
    local envs=()
    while IFS= read -r -d '' d; do
      envs+=("$(basename "$d")")
    done < <(find "$ENV_DIR" -mindepth 1 -maxdepth 1 -type d -print0 | sort -z)

    if [[ ${#envs[@]} -eq 0 ]]; then
      error "Nenhum ambiente encontrado em: ${ENV_DIR}"
    fi

    echo -e "\n${BOLD}Ambientes disponíveis:${RESET}"
    local i=1
    for e in "${envs[@]}"; do
      echo "  ${i}) ${e}"
      ((i++))
    done

    local choice
    printf "\nEscolha o ambiente [1-%d]: " "${#envs[@]}"
    read -r choice
    [[ "$choice" =~ ^[0-9]+$ && "$choice" -ge 1 && "$choice" -le "${#envs[@]}" ]] \
      || error "Opção inválida: ${choice}"
    ENVIRONMENT="${envs[$((choice-1))]}"
  fi

  # ── Stage ──────────────────────────────────────────────────────────────────
  if [[ -z "$STAGE" ]]; then
    local env_path="${ENV_DIR}/${ENVIRONMENT}"
    [[ -d "$env_path" ]] || error "Ambiente não encontrado: ${env_path}"

    local stages=()
    while IFS= read -r -d '' d; do
      stages+=("$(basename "$d")")
    done < <(find "$env_path" -mindepth 1 -maxdepth 1 -type d -print0 | sort -z)

    if [[ ${#stages[@]} -eq 0 ]]; then
      error "Nenhum stage encontrado em: ${env_path}"
    fi

    echo -e "\n${BOLD}Stages disponíveis em '${ENVIRONMENT}':${RESET}"
    local i=1
    for s in "${stages[@]}"; do
      echo "  ${i}) ${s}"
      ((i++))
    done

    local choice
    printf "\nEscolha o stage [1-%d]: " "${#stages[@]}"
    read -r choice
    [[ "$choice" =~ ^[0-9]+$ && "$choice" -ge 1 && "$choice" -le "${#stages[@]}" ]] \
      || error "Opção inválida: ${choice}"
    STAGE="${stages[$((choice-1))]}"
  fi

  # ── Comando ────────────────────────────────────────────────────────────────
  if [[ -z "$COMMAND" ]]; then
    echo -e "\n${BOLD}Comandos disponíveis:${RESET}"
    echo "  1) plan"
    echo "  2) apply"
    echo "  3) destroy"

    local choice
    printf "\nEscolha o comando [1-3]: "
    read -r choice
    case "$choice" in
      1) COMMAND="plan"    ;;
      2) COMMAND="apply"   ;;
      3) COMMAND="destroy" ;;
      *) error "Opção inválida: ${choice}" ;;
    esac
  fi

  # ── Auto-approve para apply/destroy ───────────────────────────────────────
  if [[ "$AUTO_APPROVE" == false && ( "$COMMAND" == "apply" || "$COMMAND" == "destroy" ) ]]; then
    echo ""
    printf "${YELLOW}Deseja passar --auto-approve? [s/N]: ${RESET}"
    read -r aa_choice
    if [[ "$aa_choice" =~ ^[sS]$ ]]; then AUTO_APPROVE=true; fi
  fi
}

# ---------------------------------------------------------------------------
# Carregar variáveis de um arquivo .envrc (parser manual)
# ---------------------------------------------------------------------------
_load_envrc_file() {
  local file="$1"
  [[ -f "$file" ]] || return 0

  while IFS= read -r line || [ -n "$line" ]; do
    local clean_line
    clean_line="$(echo "$line" | sed 's/^[[:space:]]*export[[:space:]]*//')"
    [[ "$clean_line" =~ ^# ]]       && continue   # comentário
    [[ "$clean_line" =~ ^source ]]  && continue   # ignora source_up_if_exists
    [[ "$clean_line" != *=* ]]      && continue   # sem '='
    local var_name var_value
    var_name="${clean_line%%=*}"
    var_value="${clean_line#*=}"
    # Remove aspas simples ou duplas ao redor do valor
    var_value="${var_value#\'}"; var_value="${var_value%\'}"
    var_value="${var_value#\"}"; var_value="${var_value%\"}"
    # Expandir referências de variáveis shell (ex: ${HOME}, $USER)
    var_value="$(eval echo "$var_value" 2>/dev/null)" || continue
    [[ -n "$var_name" && -n "$var_value" ]] && export "${var_name}=${var_value}"
  done < "$file"
}


# ---------------------------------------------------------------------------
# Carregar credenciais do .envrc pai e do ambiente selecionado
# ---------------------------------------------------------------------------
load_aws_credentials() {
  local parent_envrc="${SITE_DIR}/.envrc"
  local envrc_file="${ENV_DIR}/${ENVIRONMENT}/.envrc"

  # 1. Carregar o .envrc pai (TG_DOWNLOAD_DIR, GITHUB_TOKEN, etc.)
  if [[ -f "$parent_envrc" ]]; then
    info "Carregando variáveis do .envrc pai: ${parent_envrc}"
    _load_envrc_file "$parent_envrc"
  fi

  # 2. Carregar o .envrc do ambiente (AWS_*, DB_PASSWORD, etc.)
  if [[ ! -f "$envrc_file" ]]; then
    error "Arquivo de credenciais não encontrado: ${envrc_file}\nCertifique-se de preencher o .envrc copiando o .envrc_example antes de executar."
  fi

  info "Carregando credenciais de: ${envrc_file}"

  # Autorizar .envrc com direnv (se disponível)
  if command -v direnv &>/dev/null; then
    local envrc_dir
    envrc_dir="$(dirname "$envrc_file")"
    (cd "$envrc_dir" && direnv allow . 2>/dev/null) || true
  fi

  _load_envrc_file "$envrc_file"

  # Validações básicas
  if [[ -z "${AWS_ACCESS_KEY_ID:-}" ]]; then
    error "AWS_ACCESS_KEY_ID não definida em ${envrc_file}."
  fi
  if [[ -z "${AWS_SECRET_ACCESS_KEY:-}" ]]; then
    error "AWS_SECRET_ACCESS_KEY não definida em ${envrc_file}."
  fi
  if [[ -z "${AWS_DEFAULT_REGION:-}" ]]; then
    warn "AWS_DEFAULT_REGION não definida. Usando padrão: ${DEFAULT_REGION}"
    export AWS_DEFAULT_REGION="${DEFAULT_REGION}"
  fi
  if [[ "${AWS_DEFAULT_REGION}" != "${DEFAULT_REGION}" ]]; then
    warn "Região ${AWS_DEFAULT_REGION} difere da região do projeto (${DEFAULT_REGION})."
  fi

  # Verificar identidade AWS
  local account_id
  account_id="$(aws sts get-caller-identity --query Account --output text 2>/dev/null)" \
    && success "Identidade AWS validada. Account ID: ${account_id}" \
    || error "Não foi possível validar as credenciais AWS. Verifique as chaves fornecidas no seu .envrc."

  # Sincronizar credenciais no perfil default do AWS CLI (~/.aws/credentials)
  # para que o 'kubectl' funcione em qualquer pasta ou terminal sem precisar de direnv
  aws configure set aws_access_key_id "$AWS_ACCESS_KEY_ID" 2>/dev/null || true
  aws configure set aws_secret_access_key "$AWS_SECRET_ACCESS_KEY" 2>/dev/null || true
  aws configure set region "$AWS_DEFAULT_REGION" 2>/dev/null || true
  if [[ -n "${AWS_SESSION_TOKEN:-}" ]]; then
    aws configure set aws_session_token "$AWS_SESSION_TOKEN" 2>/dev/null || true
  else
    # Remove token obsoleto de sessões anteriores (causa InvalidClientTokenId com chaves IAM de longa duração)
    sed -i.bak '/^aws_session_token[[:space:]]*=/d' "${AWS_SHARED_CREDENTIALS_FILE:-$HOME/.aws/credentials}" 2>/dev/null || true
  fi

  # Garantir que TG_DOWNLOAD_DIR é um caminho absoluto expandido
  if [[ -n "${TG_DOWNLOAD_DIR:-}" ]]; then
    TG_DOWNLOAD_DIR="$(eval echo "${TG_DOWNLOAD_DIR}")"
    export TG_DOWNLOAD_DIR
    info "TG_DOWNLOAD_DIR: ${TG_DOWNLOAD_DIR}"
  fi

  # Validacao e fallback automatico de GITHUB_TOKEN via sessao autenticada do GitHub CLI (gh)
  local gh_repo="${GITHUB_REPOSITORY:-T0LED0/fiap}"
  if [[ -n "${GITHUB_TOKEN:-}" ]]; then
    local token_status
    token_status="$(curl -sS --connect-timeout 5 --max-time 10 -o /dev/null -w "%{http_code}" \
      -H "Authorization: Bearer ${GITHUB_TOKEN}" \
      -H "Accept: application/vnd.github+json" \
      "https://api.github.com/repos/${gh_repo}/actions/secrets/public-key" 2>/dev/null || echo "000")"
    if [[ "$token_status" != "200" && "$token_status" != "000" ]]; then
      warn "GITHUB_TOKEN do .envrc retornou HTTP ${token_status} para Actions Secrets em ${gh_repo} (faltam permissões Secrets/Variables: Read & Write)."
      if command -v gh &>/dev/null; then
        local gh_token
        gh_token="$(GITHUB_TOKEN="" GH_TOKEN="" gh auth token 2>/dev/null || true)"
        if [[ -n "$gh_token" ]]; then
          export GITHUB_TOKEN="$gh_token"
          success "Usando automaticamente o token da sessão autenticada do GitHub CLI (gh) para sincronizar Secrets e Variables."
        fi
      fi
    fi
  elif command -v gh &>/dev/null; then
    local gh_token
    gh_token="$(GITHUB_TOKEN="" GH_TOKEN="" gh auth token 2>/dev/null || true)"
    if [[ -n "$gh_token" ]]; then
      export GITHUB_TOKEN="$gh_token"
      success "GITHUB_TOKEN carregado automaticamente da sessão autenticada do GitHub CLI (gh)."
    fi
  fi

  if [[ -z "${GITHUB_TOKEN:-}" && "$COMMAND" == "apply" ]]; then
    warn "GITHUB_TOKEN não está definido (nem há sessão ativa em 'gh auth login')."
    warn "Sem GITHUB_TOKEN, o módulo 'github-actions-config' não poderá sincronizar os Secrets e Variables no GitHub."
  fi
}

# ---------------------------------------------------------------------------
# Remover a VPC Default da região atual (libera cota de VPCs e reforça segurança)
# ---------------------------------------------------------------------------
remove_default_vpc() {
  local region="${AWS_DEFAULT_REGION:-${DEFAULT_REGION}}"
  info "Verificando existência de VPC Default na região ${region}..."

  local default_vpc_id
  default_vpc_id="$(aws ec2 describe-vpcs \
    --region "$region" \
    --filters "Name=isDefault,Values=true" \
    --query "Vpcs[0].VpcId" \
    --output text 2>/dev/null || echo "None")"

  if [[ -z "$default_vpc_id" || "$default_vpc_id" == "None" || "$default_vpc_id" == "null" ]]; then
    info "Nenhuma VPC Default encontrada em ${region}."
    return 0
  fi

  warn "VPC Default detectada na região ${region}: ${BOLD}${default_vpc_id}${RESET}"
  local choice
  printf "${YELLOW}Deseja remover a VPC Default (${default_vpc_id})? [s/N]: ${RESET}"
  read -r choice
  if [[ ! "$choice" =~ ^[sSyY]$ ]]; then
    info "Remoção da VPC Default ignorada pelo usuário."
    return 0
  fi

  info "Removendo dependências e a VPC Default (${default_vpc_id})..."

  # 1. Desanexar e remover Internet Gateways vinculados à VPC Default
  local igws
  igws="$(aws ec2 describe-internet-gateways \
    --region "$region" \
    --filters "Name=attachment.vpc-id,Values=${default_vpc_id}" \
    --query "InternetGateways[].InternetGatewayId" \
    --output text 2>/dev/null || true)"
  for igw in $igws; do
    info "Removendo Internet Gateway ${igw}..."
    aws ec2 detach-internet-gateway --region "$region" --internet-gateway-id "$igw" --vpc-id "$default_vpc_id" 2>/dev/null || true
    aws ec2 delete-internet-gateway --region "$region" --internet-gateway-id "$igw" 2>/dev/null || true
  done

  # 2. Remover Subnets Default (default-for-az=true e quaisquer subnets da VPC Default)
  local subnets
  subnets="$(aws ec2 describe-subnets \
    --region "$region" \
    --filters "Name=vpc-id,Values=${default_vpc_id}" \
    --query "Subnets[].SubnetId" \
    --output text 2>/dev/null || true)"
  if [[ -n "$subnets" ]]; then
    for subnet in $subnets; do
      info "Removendo Subnet Default ${subnet}..."
      aws ec2 delete-subnet --region "$region" --subnet-id "$subnet" 2>/dev/null \
        && success "Subnet Default ${subnet} removida." \
        || warn "Não foi possível remover a Subnet ${subnet}."
    done
  else
    info "Nenhuma Subnet Default encontrada na VPC ${default_vpc_id}."
  fi

  # 3. Remover Route Tables customizadas (não-main)
  local rts
  rts="$(aws ec2 describe-route-tables \
    --region "$region" \
    --filters "Name=vpc-id,Values=${default_vpc_id}" \
    --query "RouteTables[?Associations[?Main!=\`true\`]].RouteTableId" \
    --output text 2>/dev/null || true)"
  for rt in $rts; do
    aws ec2 delete-route-table --region "$region" --route-table-id "$rt" 2>/dev/null || true
  done

  # 4. Remover Security Groups não-default
  local sgs
  sgs="$(aws ec2 describe-security-groups \
    --region "$region" \
    --filters "Name=vpc-id,Values=${default_vpc_id}" \
    --query "SecurityGroups[?GroupName!='default'].GroupId" \
    --output text 2>/dev/null || true)"
  for sg in $sgs; do
    aws ec2 delete-security-group --region "$region" --group-id "$sg" 2>/dev/null || true
  done

  # 5. Excluir a VPC Default
  if aws ec2 delete-vpc --region "$region" --vpc-id "$default_vpc_id" 2>/dev/null; then
    success "VPC Default (${default_vpc_id}) removida com sucesso em ${region}!"
  else
    warn "Não foi possível remover a VPC Default (${default_vpc_id}) — pode possuir recursos ativos vinculados."
  fi
}


# ---------------------------------------------------------------------------
# Validar entradas
# ---------------------------------------------------------------------------
validate_inputs() {
  local work_dir="${ENV_DIR}/${ENVIRONMENT}/${STAGE}"

  [[ -n "$ENVIRONMENT" ]] || error "Ambiente não especificado. Use -e <env> ou o menu interativo."
  [[ -n "$STAGE"       ]] || error "Stage não especificado. Use -s <stage> ou o menu interativo."
  [[ -n "$COMMAND"     ]] || error "Comando não especificado. Use -c <plan|apply|destroy>."

  case "$COMMAND" in
    plan|apply|destroy) ;;
    *) error "Comando inválido: '${COMMAND}'. Use: plan | apply | destroy" ;;
  esac

  [[ -d "$work_dir" ]] \
    || error "Diretório do stage não encontrado: ${work_dir}"
}

# ---------------------------------------------------------------------------
# Confirmação de segurança para comandos destrutivos
# ---------------------------------------------------------------------------
confirm_destructive() {
  if [[ "$COMMAND" == "destroy" && "$AUTO_APPROVE" == false ]]; then
    echo ""
    echo -e "${RED}${BOLD}⚠️  ATENÇÃO: você está prestes a executar 'destroy' no stage '${STAGE}'!${RESET}"
    echo -e "${RED}   Isso removerá TODA a infraestrutura do ambiente ${ENVIRONMENT}/${STAGE}.${RESET}"
    echo ""
    printf "${YELLOW}Digite 'destroy' para confirmar: ${RESET}"
    read -r confirm
    [[ "$confirm" == "destroy" ]] || { info "Operação cancelada pelo usuário."; exit 0; }
  fi
}

# ---------------------------------------------------------------------------
# Configurar kubeconfig dedicado em ~/.kube/<cluster_name> (sem ARN completo para o Lens)
# ---------------------------------------------------------------------------
configure_dedicated_kubeconfig() {
  local cluster_name="$1"
  local region="$2"
  local kube_dir="${HOME}/.kube"
  local kubeconfig_file="${kube_dir}/${cluster_name}"

  mkdir -p "$kube_dir"
  chmod 700 "$kube_dir"
  rm -f "$kubeconfig_file"

  if ! aws eks update-kubeconfig \
    --name "$cluster_name" \
    --alias "$cluster_name" \
    --region "$region" \
    --kubeconfig "$kubeconfig_file" >/dev/null 2>&1; then
    warn "Não foi possível gerar o kubeconfig dedicado em ${kubeconfig_file}."
    return 1
  fi

  # Substitui o ARN completo em clusters[].name, users[].name e contexts[].context
  # para que IDEs como Lens exibam apenas o nome curto do cluster.
  local cluster_arn
  cluster_arn="$(aws eks describe-cluster --name "$cluster_name" --region "$region" --query 'cluster.arn' --output text 2>/dev/null || true)"
  if [[ -n "$cluster_arn" && "$cluster_arn" != "None" ]]; then
    python3 - "$kubeconfig_file" "$cluster_arn" "$cluster_name" <<'PYEOF'
import sys

path, arn, name = sys.argv[1], sys.argv[2], sys.argv[3]
with open(path, "r", encoding="utf-8") as fh:
    content = fh.read()
content = content.replace(arn, name)
with open(path, "w", encoding="utf-8") as fh:
    fh.write(content)
PYEOF
  fi

  chmod 600 "$kubeconfig_file"
  success "Kubeconfig dedicado configurado (compatível com Lens): ${kubeconfig_file}"
  return 0
}

# ---------------------------------------------------------------------------
# Exportar acessos, rotas e credenciais provisionados para o arquivo ./secrets (gitignored)
# ---------------------------------------------------------------------------
write_secrets_file() {
  local cluster_name="$1"
  local region="$2"
  local kubeconfig_file="$3"
  local secrets_file="${REPO_ROOT}/secrets"

  local account_id lb_host argocd_url argocd_pass dd_url dd_pass dd_token
  local sm_name sm_json master_key service_api_key db_auth db_flags db_targeting redis_url sqs_url ddb_table

  account_id="$(aws sts get-caller-identity --query Account --output text 2>/dev/null || echo 'N/A')"
  lb_host="$(kubectl --kubeconfig "$kubeconfig_file" get svc traefik -n traefik -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)"
  if [[ -z "$lb_host" ]]; then
    lb_host="$(kubectl --kubeconfig "$kubeconfig_file" get ingress togglemaster-ingress -n togglemaster -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)"
  fi

  argocd_url="${lb_host:+http://${lb_host}/argocd}"
  argocd_pass="$(kubectl --kubeconfig "$kubeconfig_file" -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' 2>/dev/null | base64 -d 2>/dev/null || true)"

  local dd_lb_host=""
  dd_lb_host="$(kubectl --kubeconfig "$kubeconfig_file" get svc defectdojo-django -n defectdojo -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)"
  if [[ -n "$dd_lb_host" ]]; then
    dd_url="http://${dd_lb_host}"
  elif [[ -n "$lb_host" ]]; then
    dd_url="http://${lb_host}/defectdojo"
  else
    dd_url=""
  fi
  dd_pass="$(kubectl --kubeconfig "$kubeconfig_file" -n defectdojo get secret defectdojo -o jsonpath='{.data.DD_ADMIN_PASSWORD}' 2>/dev/null | base64 -d 2>/dev/null || true)"

  dd_token=""
  if [[ -n "$dd_url" && -n "$dd_pass" ]]; then
    dd_token="$(python3 - "$dd_url" "$dd_pass" <<'PYEOF'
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

  sm_name="${ENVIRONMENT}-${STAGE}-togglemaster-secrets"
  sm_json="$(aws secretsmanager get-secret-value --secret-id "$sm_name" --region "$region" --query SecretString --output text 2>/dev/null || echo '{}')"

  _json_field() {
    python3 -c 'import json,sys; d=json.loads(sys.argv[1] or "{}"); print(d.get(sys.argv[2], ""))' "$sm_json" "$1" 2>/dev/null || true
  }

  master_key="$(_json_field MASTER_KEY)"
  service_api_key="$(_json_field SERVICE_API_KEY)"
  db_auth="$(_json_field DATABASE_URL_AUTH)"
  db_flags="$(_json_field DATABASE_URL_FLAGS)"
  db_targeting="$(_json_field DATABASE_URL_TARGETING)"
  redis_url="$(_json_field REDIS_URL)"

  sqs_url="$(kubectl --kubeconfig "$kubeconfig_file" -n togglemaster get configmap togglemaster-config -o jsonpath='{.data.AWS_SQS_URL}' 2>/dev/null || true)"
  ddb_table="$(kubectl --kubeconfig "$kubeconfig_file" -n togglemaster get configmap togglemaster-config -o jsonpath='{.data.AWS_DYNAMODB_TABLE}' 2>/dev/null || true)"

  local gh_repo gh_branch oidc_role_name oidc_role_arn
  gh_repo="${GITHUB_REPOSITORY:-T0LED0/fiap}"
  gh_branch="${GITHUB_BRANCH:-master}"
  oidc_role_name="${ENVIRONMENT}-${STAGE}-github-actions-ecr-role"
  oidc_role_arn="$(aws iam get-role --role-name "$oidc_role_name" --query 'Role.Arn' --output text 2>/dev/null || true)"
  [[ "$oidc_role_arn" == "None" || "$oidc_role_arn" == "null" ]] && oidc_role_arn=""

  umask 077
  cat > "$secrets_file" <<EOF
# =============================================================================
# ToggleMaster — Dados de Acesso Provisionados pelo Terraform (${ENVIRONMENT}/${STAGE})
# Gerado automaticamente por infra.sh em $(date -u '+%Y-%m-%d %H:%M:%S UTC')
# ATENCAO: arquivo ignorado pelo Git (.gitignore: /secrets) — NAO COMMITAR
# =============================================================================

[AMBIENTE AWS & EKS]
AWS_ACCOUNT_ID=${account_id}
AWS_REGION=${region}
EKS_CLUSTER_NAME=${cluster_name}
KUBECONFIG=${kubeconfig_file}
SECRETS_MANAGER_VAULT=${sm_name}

[LOAD BALANCER UNICO (TRAEFIK NLB)]
TRAEFIK_BASE_URL=${lb_host:+http://${lb_host}}

[ARGOCD (GITOPS)]
ARGOCD_URL=${argocd_url}
ARGOCD_USER=admin
ARGOCD_PASSWORD=${argocd_pass}

[OWASP DEFECTDOJO (DEVSECOPS)]
DEFECTDOJO_URL=${dd_url}
DEFECTDOJO_SWAGGER_URL=${dd_url:+${dd_url}/api/v2/oa3/swagger-ui/}
DEFECTDOJO_USER=admin
DEFECTDOJO_PASSWORD=${dd_pass}
DEFECTDOJO_API_TOKEN=${dd_token}

[APLICACOES TOGGLEMASTER (ROTAS VIA TRAEFIK)]
# auth-service
AUTH_SERVICE_BASE_URL=${lb_host:+http://${lb_host}/auth-service}
AUTH_SERVICE_HEALTH=${lb_host:+http://${lb_host}/auth-service/health}
AUTH_ADMIN_KEYS_URL=${lb_host:+http://${lb_host}/admin/keys}
AUTH_VALIDATE_URL=${lb_host:+http://${lb_host}/validate}
AUTH_LEGACY_REWRITE_URL=${lb_host:+http://${lb_host}/auth/keys}

# flag-service
FLAG_SERVICE_BASE_URL=${lb_host:+http://${lb_host}/flag-service}
FLAG_SERVICE_HEALTH=${lb_host:+http://${lb_host}/flag-service/health}
FLAGS_API_URL=${lb_host:+http://${lb_host}/flags}

# targeting-service
TARGETING_SERVICE_BASE_URL=${lb_host:+http://${lb_host}/targeting-service}
TARGETING_SERVICE_HEALTH=${lb_host:+http://${lb_host}/targeting-service/health}
RULES_API_URL=${lb_host:+http://${lb_host}/rules}

# evaluation-service
EVALUATION_SERVICE_BASE_URL=${lb_host:+http://${lb_host}/evaluation-service}
EVALUATION_SERVICE_HEALTH=${lb_host:+http://${lb_host}/evaluation-service/health}
EVALUATE_API_URL=${lb_host:+http://${lb_host}/evaluate}

# analytics-service
ANALYTICS_SERVICE_BASE_URL=${lb_host:+http://${lb_host}/analytics-service}
ANALYTICS_SERVICE_HEALTH=${lb_host:+http://${lb_host}/analytics-service/health}
ANALYTICS_ALIAS_HEALTH=${lb_host:+http://${lb_host}/analytics/health}

[GITHUB ACTIONS (OIDC & SECRETS SINCRONIZADOS)]
GITHUB_REPOSITORY=${gh_repo}
GITHUB_BRANCH=${gh_branch}
AWS_ROLE_TO_ASSUME=${oidc_role_arn}
GITHUB_SYNCED_SECRETS=AWS_ROLE_TO_ASSUME,DEFECTDOJO_URL,DEFECTDOJO_API_KEY
GITHUB_SYNCED_VARIABLES=AWS_REGION,EKS_BASE_URL

[CREDENCIAIS DAS APLICACOES (AWS SECRETS MANAGER)]
MASTER_KEY=${master_key}
SERVICE_API_KEY=${service_api_key}

[DATA STORES AWS]
DATABASE_URL_AUTH=${db_auth}
DATABASE_URL_FLAGS=${db_flags}
DATABASE_URL_TARGETING=${db_targeting}
REDIS_URL=${redis_url}
AWS_SQS_URL=${sqs_url}
AWS_DYNAMODB_TABLE=${ddb_table}
EOF

  chmod 600 "$secrets_file"
  success "Dados de acesso, rotas e senhas salvos em: ${secrets_file} (permissão 600, ignorado pelo Git)"
}

# ---------------------------------------------------------------------------
# Limpar Load Balancers e Target Groups órfãos criados pelo Kubernetes na VPC
# (evita DependencyViolation em subnets/IGW durante o 'destroy')
# ---------------------------------------------------------------------------
cleanup_vpc_orphaned_lbs() {
  local region="${AWS_DEFAULT_REGION:-${DEFAULT_REGION}}"
  local vpc_name="${ENVIRONMENT}-${STAGE}-vpc"

  local vpc_id
  vpc_id="$(aws ec2 describe-vpcs \
    --region "$region" \
    --filters "Name=tag:Name,Values=${vpc_name}" \
    --query "Vpcs[0].VpcId" \
    --output text 2>/dev/null || echo "None")"

  if [[ -z "$vpc_id" || "$vpc_id" == "None" || "$vpc_id" == "null" ]]; then
    return 0
  fi

  local deleted_any=false

  local lb_arns
  lb_arns="$(aws elbv2 describe-load-balancers \
    --region "$region" \
    --query "LoadBalancers[?VpcId=='${vpc_id}'].LoadBalancerArn" \
    --output text 2>/dev/null || true)"
  for arn in $lb_arns; do
    [[ -z "$arn" || "$arn" == "None" ]] && continue
    warn "Removendo Load Balancer órfão na VPC ${vpc_id}: ${arn}"
    aws elbv2 delete-load-balancer --region "$region" --load-balancer-arn "$arn" 2>/dev/null || true
    deleted_any=true
  done

  local clb_names
  clb_names="$(aws elb describe-load-balancers \
    --region "$region" \
    --query "LoadBalancerDescriptions[?VPCId=='${vpc_id}'].LoadBalancerName" \
    --output text 2>/dev/null || true)"
  for name in $clb_names; do
    [[ -z "$name" || "$name" == "None" ]] && continue
    warn "Removendo Classic Load Balancer órfão na VPC ${vpc_id}: ${name}"
    aws elb delete-load-balancer --region "$region" --load-balancer-name "$name" 2>/dev/null || true
    deleted_any=true
  done

  if [[ "$deleted_any" == true ]]; then
    info "Aguardando liberação das ENIs de Load Balancer na VPC ${vpc_id}..."
    for _ in $(seq 1 30); do
      local elb_enis
      elb_enis="$(aws ec2 describe-network-interfaces \
        --region "$region" \
        --filters "Name=vpc-id,Values=${vpc_id}" "Name=description,Values=ELB *" \
        --query "NetworkInterfaces[].NetworkInterfaceId" \
        --output text 2>/dev/null || true)"
      if [[ -z "$elb_enis" || "$elb_enis" == "None" ]]; then
        success "Todas as ENIs de Load Balancer foram liberadas na VPC ${vpc_id}."
        break
      fi
      sleep 5
    done
  fi

  local tg_arns
  tg_arns="$(aws elbv2 describe-target-groups \
    --region "$region" \
    --query "TargetGroups[?VpcId=='${vpc_id}'].TargetGroupArn" \
    --output text 2>/dev/null || true)"
  for tg in $tg_arns; do
    [[ -z "$tg" || "$tg" == "None" ]] && continue
    info "Removendo Target Group órfão na VPC ${vpc_id}: ${tg}"
    aws elbv2 delete-target-group --region "$region" --target-group-arn "$tg" 2>/dev/null || true
  done
}

# ---------------------------------------------------------------------------
# Executar terragrunt run --all <comando>
# ---------------------------------------------------------------------------
run_terragrunt() {
  local work_dir="${ENV_DIR}/${ENVIRONMENT}/${STAGE}"

  header "Executando: terragrunt run --all ${COMMAND}"
  info  "Ambiente : ${BOLD}${ENVIRONMENT}${RESET}"
  info  "Stage    : ${BOLD}${STAGE}${RESET}"
  info  "Diretório: ${work_dir}"
  divider

  # Monta os argumentos extras do comando
  local tg_args=("run" "--all")

  # Se módulos específicos foram solicitados (-m / --filter), filtra apenas eles
  if [[ ${#MODULES[@]} -gt 0 ]]; then
    for mod in "${MODULES[@]}"; do
      tg_args+=("--filter" "./${mod#./}")
    done
  fi

  # Para apply e destroy, adicionar flags de aprovação quando solicitado
  if [[ "$AUTO_APPROVE" == true ]]; then
    case "$COMMAND" in
      apply|destroy)
        tg_args+=(
          "--non-interactive"
          "$COMMAND"
          "--"
          "-auto-approve"
        )
        ;;
      *)
        tg_args+=("$COMMAND")
        ;;
    esac
  else
    tg_args+=("$COMMAND")
  fi

  # Anexar quaisquer argumentos extras passados pelo usuário
  if [[ ${#EXTRA_ARGS[@]} -gt 0 ]]; then
    tg_args+=("${EXTRA_ARGS[@]}")
  fi

  echo ""
  info "Comando completo: terragrunt ${tg_args[*]}"
  divider
  echo ""

  # Durante destroy, evita que data.external.defectdojo_token tente reconectar/travar no refresh
  # e limpa Load Balancers órfãos na VPC caso o cluster EKS já não exista
  if [[ "$COMMAND" == "destroy" ]]; then
    export SKIP_DEFECTDOJO_TOKEN_FETCH="true"
    local cloud_name_check
    cloud_name_check="$(basename "$ENV_DIR")"
    local expected_cluster="${EKS_CLUSTER_NAME:-${cloud_name_check}-${ENVIRONMENT}-${STAGE}}"
    local region_check="${AWS_DEFAULT_REGION:-${DEFAULT_REGION}}"
    if ! aws eks describe-cluster --name "$expected_cluster" --region "$region_check" >/dev/null 2>&1 \
      && ! aws eks describe-cluster --name "togglemaster-cluster" --region "$region_check" >/dev/null 2>&1; then
      cleanup_vpc_orphaned_lbs
    fi
  fi

  # Executa o terragrunt a partir do diretório do stage
  local tg_exit=0
  (
    cd "$work_dir"
    terragrunt "${tg_args[@]}"
  ) || tg_exit=$?

  if [[ "$tg_exit" -ne 0 && "$COMMAND" == "destroy" ]]; then
    warn "Falha no destroy (possível Load Balancer/ENI órfão na VPC). Tentando limpeza de recursos ELB órfãos e nova tentativa..."
    cleanup_vpc_orphaned_lbs
    (
      cd "$work_dir"
      terragrunt "${tg_args[@]}"
    )
  elif [[ "$tg_exit" -ne 0 ]]; then
    exit "$tg_exit"
  fi

  if [[ "$COMMAND" == "apply" ]]; then
    echo ""
    header "Resumo da Plataforma EKS, ArgoCD & AWS Secrets Manager"
    local cloud_name
    cloud_name="$(basename "$ENV_DIR")"
    local cluster_name="${EKS_CLUSTER_NAME:-${cloud_name}-${ENVIRONMENT}-${STAGE}}"
    local region="${AWS_DEFAULT_REGION:-${DEFAULT_REGION}}"
    local kubeconfig_file="${HOME}/.kube/${cluster_name}"

    configure_dedicated_kubeconfig "$cluster_name" "$region" || true
    write_secrets_file "$cluster_name" "$region" "$kubeconfig_file" || true

    local lb_host=""
    lb_host="$(kubectl --kubeconfig "$kubeconfig_file" get svc traefik -n traefik -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)"
    if [[ -z "$lb_host" ]]; then
      lb_host="$(kubectl --kubeconfig "$kubeconfig_file" get ingress togglemaster-ingress -n togglemaster -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)"
    fi
    echo "  - Kubeconfig dedicado (Lens): ${kubeconfig_file}"
    echo "  - Arquivo local de acessos  : ${REPO_ROOT}/secrets (gitignored, chmod 600)"
    echo "  - Cofre AWS Secrets Manager : ${ENVIRONMENT}-${STAGE}-togglemaster-secrets (Sincronizado via ESO + IRSA)"
    echo "  - Região AWS                : ${region}"
    if [[ -n "$lb_host" ]]; then
      echo "  - Traefik Gateway / NLB URL : http://${lb_host}"
      echo "  - Apps ToggleMaster (paths) : /auth-service, /flag-service, /targeting-service, /evaluation-service, /analytics-service"
    fi
    if kubectl --kubeconfig "$kubeconfig_file" get ns argocd >/dev/null 2>&1; then
      if [[ -n "$lb_host" ]]; then
        echo "  - ArgoCD UI (via Traefik)   : http://${lb_host}/argocd"
      else
        echo "  - ArgoCD UI (port-forward)  : kubectl --kubeconfig ${kubeconfig_file} port-forward svc/argocd-server -n argocd 8080:80"
      fi
      echo "  - ArgoCD Admin Password     : salvo em ${REPO_ROOT}/secrets"
    fi
    if kubectl --kubeconfig "$kubeconfig_file" get ns defectdojo >/dev/null 2>&1; then
      local dd_host=""
      dd_host="$(kubectl --kubeconfig "$kubeconfig_file" get svc defectdojo-django -n defectdojo -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)"
      if [[ -n "$dd_host" ]]; then
        echo "  - DefectDojo URL (NLB)      : http://${dd_host}"
      elif [[ -n "$lb_host" ]]; then
        echo "  - DefectDojo (via Traefik)  : http://${lb_host}/defectdojo"
      else
        echo "  - DefectDojo (port-forward) : kubectl --kubeconfig ${kubeconfig_file} port-forward svc/defectdojo-django -n defectdojo 8081:80"
      fi
      echo "  - DefectDojo Admin Password : salvo em ${REPO_ROOT}/secrets"
    fi
    echo "  - GitHub Actions Secrets    : sincronizados automaticamente em ${GITHUB_REPOSITORY:-T0LED0/fiap} (AWS_ROLE_TO_ASSUME, DEFECTDOJO_URL, DEFECTDOJO_API_KEY, AWS_REGION, EKS_BASE_URL)"
    if [[ "${AUTO_TRIGGER_CI:-false}" != "true" ]]; then
      echo "  - Pipelines de Build (CI)   : NÃO disparadas automaticamente (AUTO_TRIGGER_CI=false — ambiente limpo para o vídeo)"
      echo "  - Disparar builds na demo   : for s in auth flag targeting evaluation analytics; do gh workflow run ci-\${s}-service.yml -R ${GITHUB_REPOSITORY:-T0LED0/fiap} --ref ${GITHUB_BRANCH:-master}; done"
    fi
    echo ""
  fi

  echo ""
  divider
  success "Comando '${COMMAND}' concluído com sucesso para ${ENVIRONMENT}/${STAGE}!"
}

# ---------------------------------------------------------------------------
# Exibir resumo da execução ao final
# ---------------------------------------------------------------------------
print_summary() {
  echo ""
  header "Resumo"
  echo -e "  ${BOLD}Ambiente :${RESET} ${ENVIRONMENT}"
  echo -e "  ${BOLD}Stage    :${RESET} ${STAGE}"
  echo -e "  ${BOLD}Comando  :${RESET} ${COMMAND}"
  echo -e "  ${BOLD}Diretório:${RESET} ${ENV_DIR}/${ENVIRONMENT}/${STAGE}"
  echo ""

  case "$COMMAND" in
    plan)
      info "Para aplicar as mudanças planejadas, execute:"
      echo "  $(basename "$0") -e ${ENVIRONMENT} -s ${STAGE} -c apply"
      ;;
    apply)
      info "Para desfazer, execute:"
      echo "  $(basename "$0") -e ${ENVIRONMENT} -s ${STAGE} -c destroy"
      ;;
    destroy)
      warn "Infraestrutura destruída. Para recriar, execute:"
      echo "  $(basename "$0") -e ${ENVIRONMENT} -s ${STAGE} -c apply"
      ;;
  esac
  echo ""
}

# ---------------------------------------------------------------------------
# Ponto de entrada
# ---------------------------------------------------------------------------
main() {
  header "Terragrunt — ToggleMaster"

  parse_args "$@"

  # Se algum parâmetro obrigatório estiver faltando, vai para o menu interativo
  if [[ -z "$ENVIRONMENT" || -z "$STAGE" || -z "$COMMAND" ]]; then
    NON_INTERACTIVE=false
    interactive_menu
  else
    NON_INTERACTIVE=true
  fi

  validate_inputs
  load_aws_credentials
  if [[ "$REMOVE_DEFAULT_VPC" == true && "$COMMAND" == "apply" && "$AUTO_APPROVE" == false ]]; then
    remove_default_vpc
  fi
  confirm_destructive
  run_terragrunt
  print_summary
}

main "$@"
