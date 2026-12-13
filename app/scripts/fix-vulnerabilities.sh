#!/usr/bin/env bash
set -euo pipefail

# Script de remediação automatizada das vulnerabilidades da Fase 2 nos 5 microsserviços.
# Por padrão: aplica as correções, cria o commit e executa git push para disparar CI -> DefectDojo -> ECR -> GitOps -> ArgoCD.
# Use --no-push para aplicar e commitar localmente sem enviar ao remoto, ou --dry-apply para apenas aplicar os arquivos.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

case "${1:-}" in
  --no-push)
    exec "${SCRIPT_DIR}/demo-security-cycle.sh" remediate --service all --commit
    ;;
  --dry-apply)
    exec "${SCRIPT_DIR}/demo-security-cycle.sh" remediate --service all
    ;;
  -h|--help)
    echo "Uso: $0 [--no-push | --dry-apply]"
    echo "  (sem argumentos)  Corrige os 5 serviços, cria commit e faz git push (dispara CI + DefectDojo + GitOps + ArgoCD)"
    echo "  --no-push         Corrige os 5 serviços e cria o commit localmente (sem git push)"
    echo "  --dry-apply       Apenas aplica as correções nos arquivos (sem commit nem push)"
    exit 0
    ;;
  "")
    exec "${SCRIPT_DIR}/demo-security-cycle.sh" remediate --service all --push
    ;;
  *)
    echo "Opção inválida: $1 (use --help)" >&2
    exit 1
    ;;
esac
