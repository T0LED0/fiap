#!/usr/bin/env bash
set -euo pipefail

# Automação do ciclo de demonstração DevSecOps + DefectDojo (Fase 3)
# Permite alternar de forma determinística entre:
#   - rollback  -> Baseline vulnerável entregue na Fase 2 (dispara SAST, SCA, Container Scan e DAST no CI + DefectDojo)
#   - remediate -> Estado corrigido e hardened da Fase 3 (zera vulnerabilidades bloqueantes, aprova CI e dispara GitOps/ArgoCD)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
PATCH_DIR="${SCRIPT_DIR}/demo-patches"

ALL_SERVICES=(
  "auth-service"
  "evaluation-service"
  "flag-service"
  "targeting-service"
  "analytics-service"
)

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

usage() {
  cat <<EOF
${BOLD}ToggleMaster — Automação do Ciclo DevSecOps & DefectDojo (Fase 2 ↔ Fase 3)${NC}

Uso:
  $0 <comando> [opções]

Comandos:
  status      Mostra o estado atual de cada microsserviço (VULNERABLE Fase 2 vs REMEDIATED Fase 3)
  rollback    Reverte os microsserviços para o baseline vulnerável da Fase 2 (para demonstrar falhas no CI + DefectDojo)
  remediate   Aplica automaticamente todas as correções de segurança da Fase 3 (SAST, SCA, Container e DAST)

Opções:
  --service <nome|all>   Alvo da operação: all (padrão) ou um serviço específico:
                         auth-service | evaluation-service | flag-service | targeting-service | analytics-service
  --commit               Cria automaticamente o commit Git com as alterações aplicadas
  --push                 Inclui --commit e executa git push para disparar os workflows no GitHub Actions
  --pr                   (Apenas com rollback) Cria/atualiza a branch demo/fase2-vulnerable-baseline, faz push e abre PR via gh CLI
  -h, --help             Exibe esta ajuda

Exemplos:
  # Ver status atual dos 5 microsserviços
  $0 status

  # Voltar todos os 5 serviços para o baseline vulnerável da Fase 2 e abrir PR (dispara CI vermelho + DefectDojo)
  $0 rollback --pr

  # Voltar apenas evaluation-service + flag-service (cobre SAST Gosec, SCA, Container CVE CRITICAL e OWASP ZAP DAST)
  $0 rollback --service evaluation-service
  $0 rollback --service flag-service --commit --push

  # Aplicar a correção automatizada em todos os serviços e disparar o pipeline verde + GitOps + ArgoCD
  $0 remediate --push
EOF
}

is_valid_service() {
  local target="$1"
  for svc in "${ALL_SERVICES[@]}"; do
    if [[ "${svc}" == "${target}" ]]; then
      return 0
    fi
  done
  return 1
}

detect_service_state() {
  local svc="$1"
  local patch="${PATCH_DIR}/${svc}.patch"

  if [[ ! -f "${patch}" ]]; then
    echo "MISSING_PATCH"
    return
  fi

  if git -C "${REPO_ROOT}" apply --check "${patch}" >/dev/null 2>&1; then
    echo "REMEDIATED"
  elif git -C "${REPO_ROOT}" apply --reverse --check "${patch}" >/dev/null 2>&1; then
    echo "VULNERABLE"
  else
    echo "CUSTOM"
  fi
}

print_status() {
  echo -e "\n${BOLD}${CYAN}=== Status de Segurança dos Microsserviços (Fase 2 ↔ Fase 3) ===${NC}"
  printf "%-22s %-28s %s\n" "SERVIÇO" "ESTADO" "VULNERABILIDADES DA FASE 2 COBERTAS"
  printf "%-22s %-28s %s\n" "----------------------" "----------------------------" "-------------------------------------------------------"

  for svc in "${ALL_SERVICES[@]}"; do
    local state
    state="$(detect_service_state "${svc}")"

    local desc=""
    case "${svc}" in
      auth-service)
        desc="SCA (pgx/v4, x/crypto) + Container (golang:1.23 CVE-2025-68121)"
        ;;
      evaluation-service)
        desc="SAST (Gosec G704 SSRF) + SCA (x/net) + Container (CVE-2025-68121)"
        ;;
      flag-service|targeting-service|analytics-service)
        desc="SCA (Flask 2.2.2/Werkzeug) + Container (curl/pip) + DAST (ZAP Headers)"
        ;;
    esac

    case "${state}" in
      REMEDIATED)
        printf "%-22s ${GREEN}%-28s${NC} %s\n" "${svc}" "REMEDIATED (Fase 3)" "${desc}"
        ;;
      VULNERABLE)
        printf "%-22s ${RED}%-28s${NC} %s\n" "${svc}" "VULNERABLE (Fase 2)" "${desc}"
        ;;
      *)
        printf "%-22s ${YELLOW}%-28s${NC} %s\n" "${svc}" "${state}" "${desc}"
        ;;
    esac
  done
  echo ""
}

ensure_clean_targets() {
  local svc
  for svc in "$@"; do
    local dirty
    dirty="$(git -C "${REPO_ROOT}" status --porcelain -- "app/${svc}")"
    if [[ -n "${dirty}" ]]; then
      echo -e "${RED}[ERRO] Existem alterações não commitadas em app/${svc}:${NC}"
      echo "${dirty}"
      echo -e "${YELLOW}Faça commit ou descarte as alterações em app/${svc} antes de executar rollback/remediate.${NC}"
      exit 1
    fi
  done
}

main() {
  if [[ $# -lt 1 ]]; then
    usage
    exit 1
  fi

  local cmd="$1"
  shift

  if [[ "${cmd}" == "-h" || "${cmd}" == "--help" ]]; then
    usage
    exit 0
  fi

  local service="all"
  local do_commit=false
  local do_push=false
  local do_pr=false

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --service)
        service="${2:-}"
        shift 2
        ;;
      --commit)
        do_commit=true
        shift
        ;;
      --push)
        do_commit=true
        do_push=true
        shift
        ;;
      --pr)
        do_commit=true
        do_push=true
        do_pr=true
        shift
        ;;
      -h|--help)
        usage
        exit 0
        ;;
      *)
        echo -e "${RED}[ERRO] Opção desconhecida: $1${NC}"
        usage
        exit 1
        ;;
    esac
  done

  if [[ "${cmd}" == "status" ]]; then
    print_status
    exit 0
  fi

  if [[ "${cmd}" != "rollback" && "${cmd}" != "remediate" ]]; then
    echo -e "${RED}[ERRO] Comando inválido: ${cmd}${NC}"
    usage
    exit 1
  fi

  local targets=()
  if [[ "${service}" == "all" ]]; then
    targets=("${ALL_SERVICES[@]}")
  else
    if ! is_valid_service "${service}"; then
      echo -e "${RED}[ERRO] Serviço inválido: ${service}${NC}"
      exit 1
    fi
    targets=("${service}")
  fi

  if [[ "${do_pr}" == true && "${cmd}" != "rollback" ]]; then
    echo -e "${YELLOW}[AVISO] --pr é usado apenas com rollback. Ignorando --pr no remediate.${NC}"
    do_pr=false
  fi

  if [[ "${do_pr}" == true ]]; then
    ensure_clean_targets "${targets[@]}"
    local demo_branch="demo/fase2-vulnerable-baseline"
    echo -e "${CYAN}[GIT] Preparando branch de demonstração: ${demo_branch}${NC}"
    git -C "${REPO_ROOT}" checkout -B "${demo_branch}"
  fi

  local changed_services=()

  for svc in "${targets[@]}"; do
    local patch="${PATCH_DIR}/${svc}.patch"
    local state
    state="$(detect_service_state "${svc}")"

    if [[ "${cmd}" == "rollback" ]]; then
      if [[ "${state}" == "VULNERABLE" ]]; then
        echo -e "${YELLOW}[SKIP] ${svc} já está no estado VULNERABLE (Fase 2).${NC}"
        continue
      elif [[ "${state}" != "REMEDIATED" ]]; then
        echo -e "${RED}[ERRO] ${svc} está em estado inesperado (${state}). Não foi possível aplicar o patch.${NC}"
        exit 1
      fi
      git -C "${REPO_ROOT}" apply "${patch}"
      echo -e "${RED}[ROLLBACK] ${svc} revertido para o baseline vulnerável da Fase 2.${NC}"
      changed_services+=("${svc}")
    else
      if [[ "${state}" == "REMEDIATED" ]]; then
        echo -e "${YELLOW}[SKIP] ${svc} já está no estado REMEDIATED (Fase 3).${NC}"
        continue
      elif [[ "${state}" != "VULNERABLE" ]]; then
        echo -e "${RED}[ERRO] ${svc} está em estado inesperado (${state}). Não foi possível reverter o patch.${NC}"
        exit 1
      fi
      git -C "${REPO_ROOT}" apply --reverse "${patch}"
      echo -e "${GREEN}[REMEDIATE] ${svc} corrigido automaticamente para o padrão hardened da Fase 3.${NC}"
      changed_services+=("${svc}")
    fi
  done

  if [[ ${#changed_services[@]} -eq 0 ]]; then
    echo -e "${YELLOW}[INFO] Nenhum serviço precisou ser alterado.${NC}"
    print_status
    exit 0
  fi

  local scope
  if [[ "${#changed_services[@]}" -eq "${#ALL_SERVICES[@]}" ]]; then
    scope="all services"
  else
    scope="$(IFS=,; echo "${changed_services[*]}")"
  fi

  if [[ "${do_commit}" == true ]]; then
    for svc in "${changed_services[@]}"; do
      git -C "${REPO_ROOT}" add "app/${svc}"
    done

    local commit_msg
    if [[ "${cmd}" == "rollback" ]]; then
      commit_msg="chore(demo): rollback ${scope} to Fase 2 vulnerable baseline"
    else
      commit_msg="fix(security): automated remediation of Fase 2 SAST, SCA, container and DAST findings (${scope})"
    fi

    git -C "${REPO_ROOT}" commit -m "${commit_msg}"
    echo -e "${CYAN}[GIT] Commit criado: ${commit_msg}${NC}"
  fi

  if [[ "${do_push}" == true ]]; then
    local current_branch
    current_branch="$(git -C "${REPO_ROOT}" rev-parse --abbrev-ref HEAD)"
    echo -e "${CYAN}[GIT] Enviando para origin/${current_branch}...${NC}"
    git -C "${REPO_ROOT}" push -u origin "${current_branch}"
  fi

  if [[ "${do_pr}" == true ]]; then
    if command -v gh >/dev/null 2>&1; then
      echo -e "${CYAN}[GH] Abrindo Pull Request para master...${NC}"
      gh pr create \
        --base master \
        --title "demo(security): baseline vulnerável da Fase 2 (${scope})" \
        --body "Pull Request de demonstração da Fase 3: reproduz as vulnerabilidades reais entregues na Fase 2 (SAST Gosec G704, SCA Trivy, Container Scan CVE-2025-68121 e OWASP ZAP DAST) para evidenciar o bloqueio no pipeline DevSecOps e o registro no DefectDojo." \
        || echo -e "${YELLOW}[INFO] PR já existe ou não pôde ser criado automaticamente via gh CLI.${NC}"
    else
      echo -e "${YELLOW}[INFO] GitHub CLI (gh) não encontrado. Abra o PR manualmente no GitHub para a branch atual.${NC}"
    fi
  fi

  print_status
}

main "$@"
