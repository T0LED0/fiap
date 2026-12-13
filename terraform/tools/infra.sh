#!/usr/bin/env bash
# =============================================================================
# infra.sh — Orquestrador simples de infraestrutura via Terragrunt
# =============================================================================
# Facilita a execução de 'terragrunt run --all <plan|apply|destroy>'
# com seleção interativa ou via flags de ambiente, stage e módulos.
#
# Exemplos:
#   ./infra.sh                                       # menu interativo
#   ./infra.sh -e fiap -s fase3 -c plan              # plan completo
#   ./infra.sh -e fiap -s fase3 -c apply -y          # apply sem confirmação
#   ./infra.sh -e fiap -s fase3 -c apply -m vpc      # aplica apenas 1 módulo
#   ./infra.sh -e fiap -s fase3 -c destroy -y        # destroy completo
# =============================================================================

set -euo pipefail

# ---------------------------------------------------------------------------
# Cores e logs
# ---------------------------------------------------------------------------
RED=$'\033[0;31m'; GREEN=$'\033[0;32m'; YELLOW=$'\033[1;33m'
BLUE=$'\033[0;34m'; CYAN=$'\033[0;36m'; BOLD=$'\033[1m'; RESET=$'\033[0m'

info()    { echo -e "${BLUE}[INFO]${RESET}  $*"; }
success() { echo -e "${GREEN}[OK]${RESET}    $*"; }
warn()    { echo -e "${YELLOW}[WARN]${RESET}  $*"; }
error()   { echo -e "${RED}[ERROR]${RESET} $*" >&2; exit 1; }
divider() { echo -e "${CYAN}────────────────────────────────────────${RESET}"; }

# ---------------------------------------------------------------------------
# Diretórios e defaults
# ---------------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
SITE_DIR="$(cd "${SCRIPT_DIR}/../site" && pwd)"
ENV_DIR="${SITE_DIR}/aws"
SECRETS_FILE="${REPO_ROOT}/secrets"

ENVIRONMENT=""
STAGE=""
COMMAND=""
MODULES=()
EXTRA_ARGS=()
AUTO_APPROVE=false
REMOVE_DEFAULT_VPC=false
DEFAULT_REGION="us-east-2"

# ---------------------------------------------------------------------------
# Ajuda e parse de argumentos
# ---------------------------------------------------------------------------
usage() {
  cat <<EOF

${BOLD}Uso:${RESET}
  $(basename "$0") [OPÇÕES] [-- ARGS_EXTRAS_TERRAGRUNT]

${BOLD}Opções:${RESET}
  -e, --environment <env>     Ambiente em site/aws/ (ex: fiap)
  -s, --stage <stage>         Stage dentro do ambiente (ex: fase3)
  -c, --command <cmd>         Comando: plan | apply | destroy
  -m, --module <mod>          Filtra um módulo específico (repetível)
  -y, --yes, --auto-approve   Passa --non-interactive e -auto-approve (apply/destroy)
      --remove-default-vpc    Remove a VPC Default da região (somente apply)
  -h, --help                  Exibe esta ajuda

${BOLD}Exemplos:${RESET}
  $(basename "$0")
  $(basename "$0") -e fiap -s fase3 -c plan
  $(basename "$0") -e fiap -s fase3 -c apply --auto-approve
  $(basename "$0") -e fiap -s fase3 -c destroy -y

EOF
}

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      -e|--environment|-s|--stage|-c|--command|-m|--module|--filter)
        [[ $# -ge 2 ]] || error "A opção $1 requer um valor."
        ;;
    esac

    case "$1" in
      -e|--environment)     ENVIRONMENT="$2"; shift 2 ;;
      -s|--stage)           STAGE="$2";       shift 2 ;;
      -c|--command)         COMMAND="$2";     shift 2 ;;
      -m|--module|--filter) MODULES+=("$2");  shift 2 ;;
      -y|--yes|--auto-approve) AUTO_APPROVE=true; shift ;;
      --remove-default-vpc) REMOVE_DEFAULT_VPC=true; shift ;;
      -h|--help)            usage; exit 0 ;;
      --)                   shift; EXTRA_ARGS+=("$@"); break ;;
      -*)                   error "Opção desconhecida: $1 (use --help)" ;;
      *)                    EXTRA_ARGS+=("$1"); shift ;;
    esac
  done
}

# ---------------------------------------------------------------------------
# Menu interativo (usado apenas para os campos não informados via flag)
# ---------------------------------------------------------------------------
pick_from_list() {
  local prompt="$1"
  shift
  local options=("$@")

  local i=1
  for opt in "${options[@]}"; do
    echo "  ${i}) ${opt}" >&2
    ((i++))
  done

  local choice
  printf "\n%s [1-%d]: " "$prompt" "${#options[@]}" >&2
  read -r choice
  [[ "$choice" =~ ^[0-9]+$ && "$choice" -ge 1 && "$choice" -le "${#options[@]}" ]] \
    || error "Opção inválida: ${choice}"

  echo "${options[$((choice - 1))]}"
}

list_subdirs() {
  local base_dir="$1"
  [[ -d "$base_dir" ]] || error "Diretório não encontrado: ${base_dir}"
  find "$base_dir" -mindepth 1 -maxdepth 1 -type d -exec basename {} \; | sort
}

interactive_menu() {
  echo -e "\n${BOLD}${CYAN}Terragrunt — Seleção de Ambiente${RESET}"
  divider

  if [[ -z "$ENVIRONMENT" ]]; then
    local envs=()
    while IFS= read -r d; do envs+=("$d"); done < <(list_subdirs "$ENV_DIR")
    [[ ${#envs[@]} -gt 0 ]] || error "Nenhum ambiente encontrado em: ${ENV_DIR}"
    echo -e "\n${BOLD}Ambientes disponíveis:${RESET}"
    ENVIRONMENT="$(pick_from_list "Escolha o ambiente" "${envs[@]}")"
  fi

  if [[ -z "$STAGE" ]]; then
    local stages=()
    while IFS= read -r d; do stages+=("$d"); done < <(list_subdirs "${ENV_DIR}/${ENVIRONMENT}")
    [[ ${#stages[@]} -gt 0 ]] || error "Nenhum stage encontrado em: ${ENV_DIR}/${ENVIRONMENT}"
    echo -e "\n${BOLD}Stages disponíveis em '${ENVIRONMENT}':${RESET}"
    STAGE="$(pick_from_list "Escolha o stage" "${stages[@]}")"
  fi

  if [[ -z "$COMMAND" ]]; then
    echo -e "\n${BOLD}Comandos disponíveis:${RESET}"
    COMMAND="$(pick_from_list "Escolha o comando" plan apply destroy)"
  fi

  if [[ "$AUTO_APPROVE" == false && ( "$COMMAND" == "apply" || "$COMMAND" == "destroy" ) ]]; then
    local reply
    printf "\n${YELLOW}Deseja usar --auto-approve? [s/N]: ${RESET}"
    read -r reply
    if [[ "$reply" =~ ^[sSyY]$ ]]; then
      AUTO_APPROVE=true
    fi
  fi
}

# ---------------------------------------------------------------------------
# Validação e carregamento do .envrc (mesmo comportamento do direnv)
# ---------------------------------------------------------------------------
validate_inputs() {
  [[ -n "$ENVIRONMENT" ]] || error "Ambiente não especificado (-e)."
  [[ -n "$STAGE"       ]] || error "Stage não especificado (-s)."
  [[ -n "$COMMAND"     ]] || error "Comando não especificado (-c)."

  case "$COMMAND" in
    plan|apply|destroy) ;;
    *) error "Comando inválido: '${COMMAND}'. Use: plan | apply | destroy" ;;
  esac

  [[ -d "${ENV_DIR}/${ENVIRONMENT}/${STAGE}" ]] \
    || error "Diretório do stage não encontrado: ${ENV_DIR}/${ENVIRONMENT}/${STAGE}"
}

load_env() {
  local parent_envrc="${SITE_DIR}/.envrc"
  local envrc_file="${ENV_DIR}/${ENVIRONMENT}/.envrc"

  [[ -f "$envrc_file" ]] \
    || error "Arquivo não encontrado: ${envrc_file} (copie de .envrc_example)"

  # Permite dar 'source' em arquivos .envrc que usam a diretiva do direnv
  source_up_if_exists() { :; }

  if [[ -f "$parent_envrc" ]]; then
    # shellcheck disable=SC1090
    source "$parent_envrc"
  fi
  # shellcheck disable=SC1090
  source "$envrc_file"

  [[ -n "${AWS_ACCESS_KEY_ID:-}"     ]] || error "AWS_ACCESS_KEY_ID não definida em ${envrc_file}."
  [[ -n "${AWS_SECRET_ACCESS_KEY:-}" ]] || error "AWS_SECRET_ACCESS_KEY não definida em ${envrc_file}."
  export AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-$DEFAULT_REGION}"

  local account_id
  account_id="$(aws sts get-caller-identity --query Account --output text 2>/dev/null)" \
    || error "Credenciais AWS inválidas em ${envrc_file}."
  success "AWS autenticado — Account: ${account_id} | Region: ${AWS_DEFAULT_REGION}"

  if [[ -z "${GITHUB_TOKEN:-}" && "$COMMAND" == "apply" ]]; then
    warn "GITHUB_TOKEN vazio em ${parent_envrc} (github-actions-config tentará fallback via 'gh auth token')."
  fi
}

confirm_destroy() {
  [[ "$COMMAND" == "destroy" && "$AUTO_APPROVE" == false ]] || return 0
  echo -e "\n${RED}${BOLD}ATENÇÃO: isso destruirá toda a infra de ${ENVIRONMENT}/${STAGE}.${RESET}"
  local confirm
  printf "${YELLOW}Digite 'destroy' para confirmar: ${RESET}"
  read -r confirm
  [[ "$confirm" == "destroy" ]] || { info "Cancelado."; exit 0; }
}

# ---------------------------------------------------------------------------
# Detectar e remover VPC Default na região (útil em regiões novas / FinOps)
# ---------------------------------------------------------------------------
check_default_vpc() {
  [[ "$COMMAND" == "apply" ]] || return 0

  local region="${AWS_DEFAULT_REGION:-$DEFAULT_REGION}"
  local vpc_id
  vpc_id="$(aws ec2 describe-vpcs \
    --region "$region" \
    --filters "Name=isDefault,Values=true" \
    --query "Vpcs[0].VpcId" \
    --output text 2>/dev/null || echo "None")"

  [[ -n "$vpc_id" && "$vpc_id" != "None" && "$vpc_id" != "null" ]] || return 0

  warn "VPC Default detectada na região ${region}: ${BOLD}${vpc_id}${RESET}"

  if [[ "$REMOVE_DEFAULT_VPC" == false && "$AUTO_APPROVE" == true ]]; then
    info "Sugestão: use '--remove-default-vpc' para removê-la automaticamente."
    return 0
  fi

  if [[ "$AUTO_APPROVE" == false ]]; then
    local reply
    printf "${YELLOW}Deseja remover a VPC Default (${vpc_id}) agora? [s/N]: ${RESET}"
    read -r reply
    if [[ ! "$reply" =~ ^[sSyY]$ ]]; then
      info "Remoção da VPC Default ignorada."
      return 0
    fi
  fi

  info "Removendo dependências e a VPC Default (${vpc_id}) em ${region}..."

  local igw subnet rt sg
  for igw in $(aws ec2 describe-internet-gateways --region "$region" \
    --filters "Name=attachment.vpc-id,Values=${vpc_id}" \
    --query "InternetGateways[].InternetGatewayId" --output text 2>/dev/null || true); do
    aws ec2 detach-internet-gateway --region "$region" --internet-gateway-id "$igw" --vpc-id "$vpc_id" 2>/dev/null || true
    aws ec2 delete-internet-gateway --region "$region" --internet-gateway-id "$igw" 2>/dev/null || true
  done

  for subnet in $(aws ec2 describe-subnets --region "$region" \
    --filters "Name=vpc-id,Values=${vpc_id}" \
    --query "Subnets[].SubnetId" --output text 2>/dev/null || true); do
    aws ec2 delete-subnet --region "$region" --subnet-id "$subnet" 2>/dev/null || true
  done

  for rt in $(aws ec2 describe-route-tables --region "$region" \
    --filters "Name=vpc-id,Values=${vpc_id}" \
    --query "RouteTables[?Associations[?Main!=\`true\`]].RouteTableId" --output text 2>/dev/null || true); do
    aws ec2 delete-route-table --region "$region" --route-table-id "$rt" 2>/dev/null || true
  done

  for sg in $(aws ec2 describe-security-groups --region "$region" \
    --filters "Name=vpc-id,Values=${vpc_id}" \
    --query "SecurityGroups[?GroupName!='default'].GroupId" --output text 2>/dev/null || true); do
    aws ec2 delete-security-group --region "$region" --group-id "$sg" 2>/dev/null || true
  done

  if aws ec2 delete-vpc --region "$region" --vpc-id "$vpc_id" 2>/dev/null; then
    success "VPC Default (${vpc_id}) removida em ${region}."
  else
    warn "Não foi possível remover a VPC Default (${vpc_id}) — verifique se há recursos ativos."
  fi
}

# ---------------------------------------------------------------------------
# Execução do Terragrunt
# ---------------------------------------------------------------------------
run_terragrunt() {
  local work_dir="${ENV_DIR}/${ENVIRONMENT}/${STAGE}"
  local tg_args=("run" "--all")

  if [[ ${#MODULES[@]} -gt 0 ]]; then
    for mod in "${MODULES[@]}"; do
      tg_args+=("--filter" "./${mod#./}")
    done
  fi

  if [[ "$AUTO_APPROVE" == true && ( "$COMMAND" == "apply" || "$COMMAND" == "destroy" ) ]]; then
    tg_args+=("--non-interactive" "$COMMAND" "--" "-auto-approve")
  else
    tg_args+=("$COMMAND")
  fi

  if [[ ${#EXTRA_ARGS[@]} -gt 0 ]]; then
    tg_args+=("${EXTRA_ARGS[@]}")
  fi

  # Evita tentativa de refresh do token do DefectDojo durante destroy
  if [[ "$COMMAND" == "destroy" ]]; then
    export SKIP_DEFECTDOJO_TOKEN_FETCH="true"
  fi

  echo ""
  divider
  info "Diretório : ${work_dir}"
  info "Comando   : terragrunt ${tg_args[*]}"
  divider
  echo ""

  (cd "$work_dir" && terragrunt "${tg_args[@]}")

  echo ""
  divider
  success "Concluído: ${COMMAND} em ${ENVIRONMENT}/${STAGE}"
  if [[ "$COMMAND" == "apply" ]]; then
    if [[ -x "${SCRIPT_DIR}/export-secrets.sh" ]]; then
      "${SCRIPT_DIR}/export-secrets.sh" -e "$ENVIRONMENT" -s "$STAGE" || warn "Falha ao exportar ${SECRETS_FILE}."
    fi
    local cluster_name="aws-${ENVIRONMENT}-${STAGE}"
    info "Kubeconfig: aws eks update-kubeconfig --name ${cluster_name} --region ${AWS_DEFAULT_REGION}"
  elif [[ "$COMMAND" == "destroy" && -f "$SECRETS_FILE" ]]; then
    : > "$SECRETS_FILE"
    info "Conteúdo de ${SECRETS_FILE} limpo."
  fi
  divider
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
main() {
  parse_args "$@"
  if [[ -z "$ENVIRONMENT" || -z "$STAGE" || -z "$COMMAND" ]]; then
    interactive_menu
  fi
  validate_inputs
  load_env
  check_default_vpc
  confirm_destroy
  run_terragrunt
}

main "$@"
