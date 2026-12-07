# Squad de Agentes & Guia de Operações — ToggleMaster (FIAP Fase 3)

Bem-vindo ao centro de operações do **Tech Challenge - Fase 3 (Pós-Graduação DevOps & Cloud Architecture - FIAP)**.

Na **Fase 3**, a regra oficial é: **"Se não está no código, não existe."**  
Automatizamos toda a infraestrutura na AWS via **Terraform/OpenTofu (IaC)** com estado remoto no S3, o ciclo de build e segurança via **Pipelines CI & DevSecOps** (GitHub Actions com SAST, SCA e Container Scan bloqueantes) e o deploy contínuo dos 5 microsserviços (`auth`, `flag`, `targeting`, `evaluation`, `analytics`) exclusivamente via **GitOps com ArgoCD**.

---

## 👥 Matriz de Agentes Especialistas (Fase 3)

| Agente | Especialidade | Entregáveis Principais | Skill / Regra Vinculada |
| :--- | :--- | :--- | :--- |
| 🎓 **Mentor Lead (Arquiteto)** | Visão Holística & Avaliação FIAP | Conformidade com o edital Fase 3, gap analysis (`docs/analise-fase3-gap-report.md`), governança de changelog | `fiap-challenge-standards` |
| ☁️ **Agente Cloud & IaC (Terraform)** | Infraestrutura Imutável AWS | Módulos Terraform (VPC, EKS, 3x RDS, ElastiCache, SQS, DynamoDB, 5x ECR), Backend S3 + `use_lockfile`, LabRole/IAM dedicado, GitHub OIDC, Add-ons | `togglemaster-cloud-infra` |
| 🛡️ **Agente DevSecOps & CI** | Pipelines CI & Segurança | 5 workflows GitHub Actions (PR + Push `main`), Build & Unit Test, Linter (`golangci-lint`/`flake8`), SCA (`Trivy fs`), SAST (`gosec`/`bandit`), bloqueio `CRITICAL`, Container Scan, Push ECR (`v1.0.0-<sha>`) | `togglemaster-devsecops-ci` |
| 🚀 **Agente GitOps & ArgoCD** | Entrega Contínua (CD) | Pasta `gitops/` isolada, instalação ArgoCD no EKS, `Application` com `prune` + `selfHeal`, atualização automática de tag pelo CI, UI ArgoCD | `togglemaster-gitops-argocd` |
| ☸️ **Agente Kubernetes & Plataforma** | Manifestos & Add-ons EKS | Padrões K8s em `gitops/` (requests/limits, probes `/health` porta 80), AWS Secrets Manager + ESO/IRSA, Traefik v3 Gateway API | `togglemaster-k8s-deploy` |
| ⚡ **Agente Escalabilidade & SRE** | Validação Operacional & Resiliência | Validação HPA (`evaluation-service`), KEDA/SQS (`analytics-service`), smoke tests pós-sync ArgoCD | `togglemaster-scalability-test` |
| 🐳 **Agente Docker & Local** | Laboratório Local (Pré-PR) | Dockerfiles multi-stage non-root, `app/docker-compose.yml` (9 contêineres com Floci) e validação local antes de abrir PR | `togglemaster-local-lab` |
| 🧹 **Agente Code Reviewer** | Clean Code & Pull Requests | Remoção de comentários excessivos de IA, pré-check de lint/segurança, Conventional Commits e abertura de PRs | `togglemaster-code-reviewer` |
| 🎬 **Agente Tech Lead & Vídeo** | Comunicação, FinOps & Entrega Final | Roteiro de vídeo Fase 3 (até 20 min), relatório de entrega (`.PDF`/`.txt`) e estimativa de custos AWS | `togglemaster-demo-video` |

---

## 🛠️ Como Acionar as Skills no Antigravity

Você pode acionar qualquer especialista diretamente mencionando sua skill:

- `Use a skill togglemaster-cloud-infra para refatorar o stage fase3 no Terraform com S3 lockfile e add-ons (incluindo ArgoCD).`
- `Use a skill togglemaster-devsecops-ci para criar os 5 workflows do GitHub Actions com Trivy, gosec, bandit e atualização automática do GitOps.`
- `Use a skill togglemaster-gitops-argocd para estruturar a pasta gitops/ e os manifestos Application do ArgoCD com auto-sync.`
- `Use a skill togglemaster-k8s-deploy para auditar os manifestos Kubernetes em gitops/ (ESO/IRSA, probes, requests/limits e Traefik).`
- `Use a skill togglemaster-local-lab para subir e validar o ambiente local de 9 contêineres com Floci antes do PR.`
- `Use a skill togglemaster-scalability-test para validar HPA, KEDA e DynamoDB após o sync do ArgoCD.`
- `Use a skill togglemaster-code-reviewer para revisar o código, limpar comentários redundantes e abrir o PR.`
- `Use a skill togglemaster-demo-video para preparar o roteiro do vídeo de 20 min e o relatório de entrega com custos AWS.`

---

## 📅 Matriz de Divisão de Papéis no Grupo (4 Integrantes)

1. **Integrante 1 (IaC & Cloud Architect):**
   - Evolução dos módulos Terraform/Terragrunt para o stage `fase3` (VPC, EKS, 3x RDS, ElastiCache, SQS, DynamoDB, 5x ECR).
   - Backend remoto S3 com `use_lockfile = true`, IAM Roles dedicadas (com fallback `LabRole`) e OIDC para GitHub Actions.
   - Demonstração do **Bloco 1 (IaC)** no vídeo.

2. **Integrante 2 (DevSecOps & CI Engineer):**
   - Testes unitários básicos nos 5 microsserviços (`app/*/`).
   - Criação dos 5 workflows em `.github/workflows/` (Build/Test, Linter, SCA Trivy, SAST gosec/bandit, regra de bloqueio `CRITICAL`, Container Scan e push ECR `v1.0.0-<sha>`).
   - Demonstração do **Bloco 2 (Pipeline DevSecOps: falha proposital → correção → aprovação)** no vídeo.

3. **Integrante 3 (GitOps & Platform Engineer):**
   - Estruturação da pasta `gitops/` limpa (sem segredos — AWS Secrets Manager + ESO/IRSA + Traefik Gateway API).
   - Instalação do ArgoCD no EKS via Terraform/Helm, criação dos manifestos `Application` (`prune: true`, `selfHeal: true`) e integração do step de tag bump automático no CI.
   - Demonstração dos **Blocos 3 e 4 (GitOps tag bump + ArgoCD Auto-Sync UI)** no vídeo.

4. **Integrante 4 (SRE, FinOps & Tech Lead de Entrega):**
   - Auditoria de segurança (`docs/audit/security-audit-fase3.md`), validação E2E pós-sync e escalabilidade (HPA/KEDA).
   - Simulação na **AWS Pricing Calculator** (print obrigatório de estimativa de custos).
   - Coordenação da gravação do vídeo (até 20 min) e elaboração do relatório final (`.PDF`/`.txt`).

---

## 🎯 Critérios de Aceite da Fase 3 (90% da Nota da Fase)

- [ ] **IaC Completo (Terraform):** VPC (Subnets Públicas/Privadas, IGW, Route Tables), EKS + Node Groups (suporte a `LabRole` ou IAM dedicado), 3x RDS PostgreSQL, 1x ElastiCache Redis, 1x DynamoDB (`ToggleMasterAnalytics`), 1x SQS e 5x ECR provisionados 100% via código.
- [ ] **Estado Remoto S3:** `terraform.tfstate` armazenado em Bucket S3 remoto (nunca local) com lock (`use_lockfile = true`).
- [ ] **CI & DevSecOps (5 Microsserviços):** Workflows rodando a cada PR e Push na `main` com Build & Unit Test, Linter (`golangci-lint` / `flake8`), SCA (`Trivy fs`), SAST (`gosec` / `bandit`), **bloqueio em vulnerabilidade `CRITICAL`**, Container Scan (`Trivy image`) e Push no ECR com tag de commit hash (`v1.0.0-<sha>`).
- [ ] **Zero Credenciais em Texto Puro:** Segredos gerenciados via **AWS Secrets Manager + ESO + IRSA** (nenhuma senha de banco ou chave AWS no Git).
- [ ] **CD & GitOps (ArgoCD):** Manifestos isolados em `gitops/`, ArgoCD instalado no EKS, pipeline CI atualizando automaticamente a tag no `deployment.yaml` e ArgoCD sincronizando os 5 microsserviços automaticamente (`Synced` + `Healthy` na UI).
- [ ] **Vídeo (até 20 min):** Demonstração prática de IaC (`plan`/`apply` + AWS), Pipeline DevSecOps (falha de segurança → correção → aprovação), GitOps (atualização de tag) e ArgoCD (auto-sync na UI).
- [ ] **Relatório Final (`.PDF` ou `.txt`):** Nomes dos participantes, link da documentação e vídeo, resumo dos desafios/decisões e **print da estimativa de custos da AWS**.

---

## 🚦 Quality Gates & Documentos de Referência

Consulte sempre os documentos vivos antes de executar alterações:
- **Gap Report da Fase 3:** `docs/analise-fase3-gap-report.md`
- **Auditoria de Segurança Fase 3:** `docs/audit/security-audit-fase3.md`
- **Roteiro do Vídeo (20 min):** `docs/entrega/roteiro-video-demo.md`
- **Template do Relatório de Entrega:** `docs/entrega/relatorio-entrega-fase3.md`
- **Changelog do Projeto:** `docs/changelog/README.md`

### Scripts de Validação Disponíveis
1. **Gate Local (Pré-PR):** `app/scripts/validate-local.sh` (9 contêineres com Floci e fluxo E2E local).
2. **Gate K8s & GitOps:** `.agents/skills/togglemaster-k8s-deploy/scripts/validate-k8s.sh` (namespace, requests/limits, probes `/health`, services porta 80 e Traefik LB).
3. **Gate Operacional (HPA/KEDA/DynamoDB):** `.agents/skills/togglemaster-scalability-test/scripts/validate-scalability.sh`.
4. **Automação de PR:** `.agents/skills/code-reviewer/scripts/review-and-pr.sh`.

---

## 📅 Cronograma de Execução Sugerido (Fase 3)

| Etapa | Foco Técnico | Responsáveis | Critério de Aceite (DoD) |
| :--- | :--- | :--- | :--- |
| **Etapa 0** | Leitura do Edital, Gap Analysis e Atualização de Docs/Agentes | Toda a Equipe | `docs/analise-fase3-gap-report.md`, `.agents/` e `AGENTS.md` alinhados à Fase 3. |
| **Etapa 1** | Refatoração Terraform `fase3` + S3 `use_lockfile` + Add-ons (ArgoCD + GitHub OIDC) | Integrante 1 + Integrante 3 | `terragrunt run --all plan/apply` limpo, state no S3 e ArgoCD acessível no EKS. |
| **Etapa 2** | Estrutura `gitops/` + Manifestos `Application` do ArgoCD (5 serviços) | Integrante 3 + Integrante 1 | Os 5 microsserviços `Synced` e `Healthy` na UI do ArgoCD sem `kubectl apply` manual. |
| **Etapa 3** | Unit Tests + 5 Workflows CI/DevSecOps + Tag Bump Automático no GitOps | Integrante 2 + Integrante 4 | Bloqueio `CRITICAL` comprovado, correção aprovada, imagem `v1.0.0-<sha>` no ECR e sync automático no ArgoCD. |
| **Etapa 4** | Simulação AWS Pricing Calculator, Gravação do Vídeo (20 min) e Relatório Final | Integrante 4 + Toda a Equipe | Vídeo no YouTube (não-listado), relatório `.PDF`/`.txt` com print de custos e repositório revisado. |
