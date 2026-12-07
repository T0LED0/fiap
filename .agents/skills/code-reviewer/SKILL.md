---
name: togglemaster-code-reviewer
description: >-
  Use esta skill para acionar o revisor de código na Fase 3: elimina comentários excessivos gerados por IA, valida conformidade com linters/SAST/SCA (golangci-lint, flake8, gosec, bandit, Trivy), sugere Conventional Commits e abre Pull Requests disparando os pipelines DevSecOps.
---

# Agente Revisor de Código & Engenheiro de PR (ToggleMaster — Fase 3)

Esta skill orienta a atuação do **Agente Code Reviewer** na **Fase 3**, garantindo código limpo (Clean Code), aderência prévia aos checks de **DevSecOps** (Lint, SAST, SCA), commits semânticos e abertura de Pull Requests que acionam automaticamente os workflows de CI/CD.

---

## 1. Pilares de Revisão na Fase 3

### A. Auditoria de Comentários (Anti-AI-Bloat)
- **Remover:** comentários que apenas narram o óbvio do código, divisores decorativos excessivos e código morto comentado.
- **Manter:** justificativas arquiteturais não evidentes, workarounds técnicos documentados, restrições de segurança/compliance (ex: compatibilidade `LabRole` AWS Academy, `[skip ci]` no GitOps) e docstrings concisas em APIs exportadas.

### B. Pré-Checklist DevSecOps (Antes de Abrir PR)
Antes de submeter o Pull Request que acionará `.github/workflows/`:
1. **Zero Segredos ou Credenciais:** Verificar ausência de senhas, strings de conexão RDS, tokens AWS ou Secrets Base64 em `app/`, `terraform/` e `gitops/`.
2. **Qualidade & Linting:** Código Go limpo para `golangci-lint` e Python limpo para `flake8`/`pylint`.
3. **Segurança (SAST & SCA):** Sem funções inseguras detectáveis por `gosec`/`bandit` e sem CVEs `CRITICAL` nas dependências (`go.mod`, `requirements.txt`) ou Dockerfiles (`Trivy`).
4. **Higiene GitOps:** Alterações em `gitops/` nunca devem conter credenciais nem tags `:latest`.
5. **Governança:** Alterações técnicas relevantes registradas sequencialmente em `docs/changelog/`.

---

## 2. Padrão de Mensagens de Commit (Conventional Commits)

```text
<tipo>(<escopo>): <descrição no imperativo e em minúsculas>

[corpo opcional destacando decisões técnicas]
```

**Tipos válidos:** `feat`, `fix`, `refactor`, `docs`, `style`, `test`, `ci`, `chore`, `build`.  
**Escopos comuns na Fase 3:** `iac`, `ci`, `devsecops`, `gitops`, `argocd`, `auth`, `flag`, `targeting`, `evaluation`, `analytics`, `docs`.

> **Nota GitOps:** Commits automáticos do pipeline CI atualizando tags em `gitops/<service>/deployment.yaml` devem incluir `[skip ci]` no final da mensagem para evitar loops de execução.

---

## 3. Fluxo de Git & Abertura de Pull Request (GitHub Actions / GitLab)

### GitHub (Recomendado na Fase 3 para GitHub Actions):
```bash
git checkout -b feat/ci-devsecops-auth-service
git add app/auth-service/ .github/workflows/ci-auth-service.yml
git commit -m "ci(auth): add devsecops pipeline with trivy and gosec"
git push -u origin feat/ci-devsecops-auth-service
gh pr create \
  --title "ci(auth): add devsecops pipeline with trivy and gosec" \
  --body "Implementa pipeline CI/DevSecOps com Build, Unit Tests, golangci-lint, Trivy SCA/Image e gosec."
```

### GitLab (Alternativa via Git Push Options):
```bash
git push origin <branch> \
  -o merge_request.create \
  -o merge_request.target=main \
  -o merge_request.title="<commit-msg>" \
  -o merge_request.description="Revisão automatizada e validação de pipeline."
```

---

## 4. Script Utilitário

O script auxiliar `.agents/skills/code-reviewer/scripts/review-and-pr.sh` automatiza a criação de branch, revisão de diff, commit semântico e abertura de PR/MR.
