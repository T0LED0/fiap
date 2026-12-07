# Diretrizes Oficiais - ToggleMaster Fase 3

Ao desenvolver ou analisar códigos, módulos Terraform, workflows de CI/CD, manifestos GitOps e documentações neste repositório, siga estritamente estas diretrizes alinhadas ao edital **POSTECH - Tech Challenge - Fase 3**:

> **Regra de Ouro da Fase 3:** *"Se não está no código, não existe."*  
> Toda infraestrutura deve ser imutável (Terraform/OpenTofu), toda alteração de código deve passar por pipelines DevSecOps bloqueantes e todo deploy de aplicação no EKS deve ocorrer exclusivamente via **GitOps (ArgoCD)** — proibido `kubectl apply` manual de aplicações ou credenciais em texto puro.

---

## 1. Infraestrutura como Código (Terraform / OpenTofu + Terragrunt)

- **100% Provisionado via Código:** Substituir qualquer criação manual por módulos Terraform reutilizáveis em `terraform/modules/aws/`:
  - **Networking:** VPC, Subnets Públicas e Privadas Multi-AZ, Internet Gateway, NAT Gateway, Route Tables e Security Groups.
  - **Cluster EKS:** Cluster Kubernetes e Managed Node Groups em subnets privadas.
  - **Bancos de Dados:** 3 instâncias RDS PostgreSQL (`auth_db`, `flags_db`, `targeting_db`), 1 Cluster ElastiCache Redis e 1 Tabela DynamoDB (`ToggleMasterAnalytics`).
  - **Mensageria & Registry:** 1 Fila SQS (`togglemaster-events`) e 5 repositórios Amazon ECR (`togglemaster/<service>`).
  - **Add-ons do Cluster:** ArgoCD, External Secrets Operator (ESO), Traefik v3 (Gateway API), KEDA e Metrics Server provisionados via IaC (Terraform/Helm).
- **Backend Remoto Obrigatório:** O `terraform.tfstate` **NUNCA** pode permanecer local nem ser commitado no Git. Utilizar Bucket S3 remoto com criptografia AES-256, versionamento e lock nativo (`use_lockfile = true`).
- **Estratégia AWS (Conta Padrão vs AWS Academy):**
  - **Decisão do Grupo (Opção B — Conta Padrão):** Criação de IAM Roles dedicadas via Terraform (EKS, Node Groups, IRSA via OIDC, GitHub Actions OIDC para ECR), AWS Secrets Manager + ESO e KEDA nativo.
  - **Compatibilidade AWS Academy (Opção A — Contingência):** Manter suporte à variável `lab_role_arn` (via `data "aws_iam_role"` ou variável de ambiente) para evitar criação de IAM Roles/Policies caso seja necessário validar em conta Academy.

---

## 2. Pipeline de Integração Contínua (CI) & DevSecOps

- **Cobertura Total:** Workflows automatizados (GitHub Actions em `.github/workflows/`) para **cada um dos 5 microsserviços** (`auth-service`, `flag-service`, `targeting-service`, `evaluation-service`, `analytics-service`), executando em todo **Pull Request** e **Push na `main`**.
- **Estágios Obrigatórios em Cada Pipeline:**
  1. **Build & Unit Test:** Compilação e execução dos testes unitários (`go test ./...` ou `pytest`).
  2. **Linter / Static Analysis:** `golangci-lint` (Go) e `flake8` / `pylint` (Python).
  3. **Security Scan (SAST & SCA):**
     - **SCA:** Varredura de dependências com `Trivy` em modo `fs` (ou OWASP Dependency Check).
     - **SAST:** Análise estática de segurança com `gosec` (Go) e `bandit` (Python) ou SonarCloud.
     - **Regra de Bloqueio Obrigatória:** Qualquer vulnerabilidade de severidade **CRÍTICA (`CRITICAL`)** deve falhar o pipeline (`exit-code: 1`) e impedir o build/push.
  4. **Docker Build, Container Scan & Push ECR:**
     - Construir a imagem multi-stage.
     - Executar **Container Scan com Trivy** na imagem (bloqueando em `CRITICAL`).
     - Autenticar no AWS ECR (preferencialmente via OIDC IAM Role, evitando chaves estáticas) e publicar com **tag contendo o commit hash** (ex: `v1.0.0-<short-sha>`).
- **Docker e Imagens de Contêiner:**
  - Todo Dockerfile deve utilizar **multi-stage build** e **usuário não-root** (`USER nonroot` ou `USER appuser`).
  - **Versionamento Explícito (Anti-latest):** Nunca utilizar a tag `:latest` em imagens base, containers do Compose ou Deployments K8s. Usar versões estáveis fixadas (`postgres:15.19-alpine`, `redis:7.4.11-alpine`, `floci/floci:2.3.0-compat`, `golang:1.23.12-alpine`, `alpine:3.20.10`, `python:3.11.17-slim`).
  - **Padronização de Portas:** Aplicações escutam internamente na **porta 80** (`ENV PORT=80`, `EXPOSE 80`); no `app/docker-compose.yml` mapeiam para `8001:80` a `8005:80`.

---

## 3. Entrega Contínua (CD) & GitOps com ArgoCD

- **Proibido Push Direto / `kubectl apply` Manual:** O deploy dos 5 microsserviços no EKS é gerenciado exclusivamente por **GitOps** via **ArgoCD**.
- **Estrutura de GitOps Dedicada:** Manter os manifestos Kubernetes das aplicações isolados na pasta `gitops/` do monorepo (ou repositório GitOps separado), sem misturar código de aplicação ou Terraform.
- **Atualização Automática de Tag pelo CI:** No estágio final do pipeline de CI (após push bem-sucedido no ECR na branch `main`), atualizar automaticamente a tag da imagem no `deployment.yaml` do microsserviço correspondente em `gitops/` (ex: `v1.0.0-<short-sha>`) com commit automatizado (`[skip ci]`).
- **Auto-Sync no ArgoCD:** Configurar os objetos `Application` do ArgoCD com política `automated` (`prune: true`, `selfHeal: true`) monitorando os 5 microsserviços no namespace `togglemaster`.
- **Padrões de Manifestos Kubernetes:**
  - `resources.requests` e `resources.limits` explícitos em todos os containers.
  - `containerPort: 80`, `Service` ClusterIP na porta `80` e `livenessProbe` / `readinessProbe` em `/health` na porta `80`.
  - **Zero Segredos no Git:** Credenciais de RDS, Redis e chaves de API armazenadas no **AWS Secrets Manager** e sincronizadas via **External Secrets Operator (ESO)** usando **IRSA** (`ServiceAccount` `togglemaster-sa`).
  - Roteamento externo via **Traefik v3 + Kubernetes Gateway API (`HTTPRoute` + `Ingress`)** sobre AWS NLB.

---

## 4. Laboratório Local, Qualidade de Código e Entregáveis

- **Ambiente Local (Floci):** O `app/docker-compose.yml` com **Floci** (`floci/floci:2.3.0-compat` na porta `4566`) permanece como laboratório local rápido para validar alterações antes de abrir Pull Requests.
- **Princípio de Simplicidade & Clean Code:** Código simples, limpo, sem comentários óbvios gerados por IA e commits seguindo **Conventional Commits**.
- **Entregáveis da Fase 3:**
  - Vídeo de demonstração (até 20 min): IaC (`plan`/`apply` + AWS) → Pipeline DevSecOps (falha proposital em segurança → correção → aprovação) → GitOps (atualização automática de tag) → ArgoCD (detecção e sync automático dos 5 serviços na UI).
  - Relatório de entrega (`.PDF` ou `.txt`): nomes dos participantes, links da documentação e vídeo, resumo dos desafios/decisões e **print da estimativa de custos da AWS**.

---

## 5. Governança e Registro de Alterações (`docs/changelog/`)

- Toda alteração técnica relevante (módulos Terraform, workflows CI/CD, manifestos GitOps, documentação ou automações) deve ser registrada sequencialmente em `docs/changelog/` e indexada em `docs/changelog/README.md`.
- Antes de iniciar novas tarefas ou refatorações, consulte `docs/analise-fase3-gap-report.md`, `docs/changelog/` e `docs/audit/` para preservar rastreabilidade e evitar regressões.
