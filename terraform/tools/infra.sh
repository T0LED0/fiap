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
  if [[ -n "${GITHUB_TOKEN:-}" && "$COMMAND" == "apply" ]]; then
    local token_status
    token_status="$(curl -sS --connect-timeout 5 --max-time 10 -o /dev/null -w "%{http_code}" \
      -H "Authorization: Bearer ${GITHUB_TOKEN}" \
      -H "Accept: application/vnd.github+json" \
      "https://api.github.com/repos/${gh_repo}/actions/secrets/public-key" 2>/dev/null || echo "000")"
    if [[ "$token_status" == "401" || "$token_status" == "403" ]]; then
      warn "GITHUB_TOKEN do .envrc retornou HTTP ${token_status} para Actions Secrets em ${gh_repo} (faltam permissões Secrets/Variables/Actions: Read & Write)."
      if command -v gh &>/dev/null; then
        local gh_token
        gh_token="$(GITHUB_TOKEN="" GH_TOKEN="" gh auth token 2>/dev/null || true)"
        if [[ -n "$gh_token" ]]; then
          export GITHUB_TOKEN="$gh_token"
          success "Usando automaticamente o token da sessão autenticada do GitHub CLI (gh) com escopo repo/workflow."
        fi
      fi
    fi
  elif [[ -z "${GITHUB_TOKEN:-}" ]] && command -v gh &>/dev/null; then
    local gh_token
    gh_token="$(GITHUB_TOKEN="" GH_TOKEN="" gh auth token 2>/dev/null || true)"
    if [[ -n "$gh_token" ]]; then
      export GITHUB_TOKEN="$gh_token"
      success "GITHUB_TOKEN carregado automaticamente da sessão autenticada do GitHub CLI (gh)."
    fi
  fi

  if [[ -z "${GITHUB_TOKEN:-}" && "$COMMAND" == "apply" ]]; then
    warn "GITHUB_TOKEN não está definido (nem há sessão ativa em 'gh auth login')."
    warn "Sem GITHUB_TOKEN, o módulo 'github-actions-config' não criará os secrets no GitHub e o bootstrap Day-0 do 'argocd-apps' não poderá disparar as pipelines CI."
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

  # Executa o terragrunt a partir do diretório do stage
  (
    cd "$work_dir"
    terragrunt "${tg_args[@]}"
  )

  if [[ "$COMMAND" == "apply" ]]; then
    echo ""
    header "Resumo da Plataforma EKS, ArgoCD & AWS Secrets Manager"
    aws eks update-kubeconfig --name togglemaster-cluster --region "${AWS_DEFAULT_REGION:-${DEFAULT_REGION}}" >/dev/null 2>&1 || true
    local lb_host=""
    lb_host="$(kubectl get ingress togglemaster-ingress -n togglemaster -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)"
    if [[ -z "$lb_host" ]]; then
      lb_host="$(kubectl get svc traefik -n traefik -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)"
    fi
    echo "  - Cofre AWS Secrets Manager : ${ENVIRONMENT}-${STAGE}-togglemaster-secrets (Sincronizado via ESO + IRSA)"
    echo "  - Região AWS                : ${AWS_DEFAULT_REGION:-us-east-2}"
    if [[ -n "$lb_host" ]]; then
      echo "  - Traefik Gateway / NLB URL : http://${lb_host}"
    fi
    if kubectl get ns argocd >/dev/null 2>&1; then
      echo "  - ArgoCD UI (port-forward)  : kubectl port-forward svc/argocd-server -n argocd 8080:80"
      echo "  - ArgoCD Admin Password     : kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d && echo"
    fi
    if kubectl get ns defectdojo >/dev/null 2>&1; then
      local dd_host=""
      dd_host="$(kubectl get svc defectdojo-django -n defectdojo -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)"
      if [[ -n "$dd_host" ]]; then
        echo "  - DefectDojo URL (NLB)      : http://${dd_host}"
      else
        echo "  - DefectDojo (port-forward) : kubectl port-forward svc/defectdojo-django -n defectdojo 8081:80"
      fi
      echo "  - DefectDojo Admin Password : kubectl -n defectdojo get secret defectdojo -o jsonpath='{.data.DD_ADMIN_PASSWORD}' | base64 -d && echo"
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
