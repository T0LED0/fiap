#!/usr/bin/env bash
set -e

# ==============================================================================
# Script de Automação do Agente Code Reviewer & Git PR
# ==============================================================================

RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo -e "${BLUE}=======================================================${NC}"
echo -e "${BLUE}🔍 ToggleMaster - Revisor de Código & Automação de PR${NC}"
echo -e "${BLUE}=======================================================${NC}"

# 1. Verificar se há alterações não commitadas
if [ -z "$(git status --porcelain)" ]; then
    echo -e "${YELLOW}⚠️ Nenhuma alteração pendente no repositório.${NC}"
    exit 0
fi

echo -e "\n${GREEN}[Passo 1/4] Arquivos modificados a serem revisados:${NC}"
git status --short

CURRENT_BRANCH=$(git branch --show-current)
echo -e "\nBranch atual: ${YELLOW}$CURRENT_BRANCH${NC}"

# Se estiver na main, sugere branch de feature
TARGET_BRANCH="$CURRENT_BRANCH"
if [ "$CURRENT_BRANCH" == "main" ] || [ "$CURRENT_BRANCH" == "master" ]; then
    echo -e "\n${YELLOW}Você está na branch principal ($CURRENT_BRANCH).${NC}"
    SUGGESTED_BRANCH="refactor/code-review-$(date +%Y%m%d%H%M)"
    read -r -p "Digite o nome da nova branch [$SUGGESTED_BRANCH]: " INPUT_BRANCH
    TARGET_BRANCH="${INPUT_BRANCH:-$SUGGESTED_BRANCH}"
    git checkout -b "$TARGET_BRANCH"
    echo -e "${GREEN}✅ Criada e alternada para branch: $TARGET_BRANCH${NC}"
fi

# 2. Exibir resumo das modificações para validação humana
echo -e "\n${GREEN}[Passo 2/4] Resumo das alterações:${NC}"
git diff --stat

# 3. Solicitar ou sugerir mensagem de commit
echo -e "\n${GREEN}[Passo 3/4] Mensagem de Commit (Conventional Commits):${NC}"
DEFAULT_COMMIT="refactor: clean redundant ai comments and streamline code"
read -r -p "Mensagem de commit [$DEFAULT_COMMIT]: " INPUT_COMMIT
COMMIT_MSG="${INPUT_COMMIT:-$DEFAULT_COMMIT}"

git add .
git commit -m "$COMMIT_MSG"
echo -e "${GREEN}✅ Commit realizado com sucesso: \"$COMMIT_MSG\"${NC}"

# 4. Envio ao remote com criação de PR / Merge Request
echo -e "\n${GREEN}[Passo 4/4] Enviando para o remote e criando PR/MR...${NC}"
REMOTE_URL=$(git remote get-url origin 2>/dev/null || echo "")

if [[ "$REMOTE_URL" == *"gitlab"* ]]; then
    echo -e "Detectado remote GitLab. Criando Merge Request via Git Push Options..."
    git push origin "$TARGET_BRANCH" \
        -o merge_request.create \
        -o merge_request.target=main \
        -o merge_request.title="$COMMIT_MSG" \
        -o merge_request.description="Revisão automatizada de código: remoção de comentários prolixos e padronização."
    echo -e "${GREEN}🎉 Merge Request criado com sucesso no GitLab!${NC}"
elif command -v gh >/dev/null 2>&1; then
    echo -e "Enviando branch e criando PR via GitHub CLI..."
    git push -u origin "$TARGET_BRANCH"
    gh pr create --title "$COMMIT_MSG" --body "Revisão e limpeza de código realizada pelo Code Reviewer."
    echo -e "${GREEN}🎉 Pull Request criado com sucesso no GitHub!${NC}"
else
    echo -e "Enviando branch para o remote origin..."
    git push -u origin "$TARGET_BRANCH"
    echo -e "${GREEN}✅ Branch enviada para o remote origin.${NC}"
    echo -e "Acesse o painel do seu provedor Git para concluir a abertura do PR/MR."
fi
