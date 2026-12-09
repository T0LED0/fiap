# ToggleMaster — IaC, DevSecOps CI/CD & GitOps (FIAP Fase 3)

> **FIAP — Pós-Graduação em DevOps & Cloud Architecture (POSTECH)**  
> **Tech Challenge — Fase 3**  
> *"Se não está no código, não existe."*

---

## 👥 Integrantes do Grupo

| Nome do Aluno | RM |
| :--- | :---: |
| **Kayky Santos da Cunha Couto** | `rm376244` |
| **Lúcio Alves Toledo** | `rm375870` |
| **Bruno Alexandre Manoel de Freitas** | `rm376273` |
| **Beatriz da Silva Castro** | `rm376696` |

---

## 📖 Sobre o Projeto

O **ToggleMaster** é uma plataforma distribuída de gerenciamento e avaliação de **Feature Flags** composta por **5 microsserviços independentes** em Go e Python:

| Microsserviço | Linguagem | Responsabilidade | Data Store / Integração |
| :--- | :---: | :--- | :--- |
| **`auth-service`** | Go | Geração e validação de API Keys (SHA-256 + `ConstantTimeCompare`) | RDS PostgreSQL (`auth_db`) |
| **`flag-service`** | Python (Flask) | CRUD de definições de feature flags | RDS PostgreSQL (`flags_db`) |
| **`targeting-service`** | Python (Flask) | Regras de segmentação e rollout percentual | RDS PostgreSQL (`targeting_db`) |
| **`evaluation-service`** | Go | Hot path de avaliação de flags em baixa latência | ElastiCache Redis + Amazon SQS |
| **`analytics-service`** | Python (Worker) | Consumo assíncrono de eventos e persistência analítica | Amazon SQS + Amazon DynamoDB |

Na **Fase 3**, eliminamos completamente operações manuais (`kubectl apply` local, provisionamento no console, credenciais em texto puro e deploy sem validação de segurança), automatizando toda a infraestrutura e o ciclo de entrega com **Terraform/OpenTofu + Terragrunt**, **GitHub Actions (DevSecOps)** e **ArgoCD (GitOps)**.

---

## 🏛️ Arquitetura Fim-a-Fim (IaC + DevSecOps + GitOps)

```mermaid
flowchart LR
    subgraph Dev ["Fluxo de Desenvolvimento"]
        PR["Pull Request / Push (master)"]
    end

    subgraph CI ["GitHub Actions (Pipelines DevSecOps)"]
        Test["1. Build & Unit Test\n(go test / pytest)"]
        Lint["2. Linter\n(golangci-lint / flake8)"]
        Sec["3. SAST, SCA & OWASP (Bloqueia CRITICAL)\nTrivy fs | gosec/bandit | Semgrep OWASP | Dep-Check"]
        Img["4. Docker Build, Trivy Image & DAST\nOWASP ZAP Baseline -> OIDC Push ECR (v1.0.0-sha)"]
        Bump["5. Auto-Bump GitOps\ngitops/<service>/deployment.yaml [skip ci]"]
        Test --> Lint --> Sec --> Img --> Bump
    end

    subgraph IaC ["Terraform / OpenTofu + Terragrunt (fase3)"]
        TF["12 Módulos AWS & GitHub\n(VPC, EKS, 3x RDS, Redis, SQS, DynamoDB, 5x ECR,\nGitHub OIDC, Add-ons/ArgoCD/DefectDojo, GitHub Secrets)"]
        S3["S3 Remote State\n(encrypt + use_lockfile = true)"]
        TF --- S3
    end

    subgraph AWS ["AWS Cloud (EKS + Serviços Gerenciados)"]
        ECR["Amazon ECR\n(5 Repos IMMUTABLE)"]
        SM["AWS Secrets Manager\n+ KMS + IRSA"]
        Argo["ArgoCD\n(Auto-Sync: prune + selfHeal)"]
        Dojo["OWASP DefectDojo\n(Gestão de Vulnerabilidades)"]
        K8s["Namespace togglemaster\n5 Microsserviços + ESO + Traefik v3\n+ HPA + KEDA"]
        Data["3x RDS PostgreSQL\nElastiCache Redis\nSQS + DynamoDB"]

        Argo -->|Sync automático| K8s
        ECR -->|Pull v1.0.0-sha| K8s
        SM -->|External Secrets via IRSA| K8s
        K8s --> Data
    end

    PR --> Test
    Sec -->|API v2 Import| Dojo
    Img -->|Trivy + ZAP Reports| Dojo
    Img --> ECR
    Bump -->|Commit na master| Argo
    TF -->|Provisiona| AWS
```

---

## 📁 Estrutura do Repositório

```text
.
├── .github/
│   ├── scripts/
│   │   ├── upload-defectdojo.sh  # Upload automático de relatórios via DefectDojo API v2
│   │   ├── sync-security-issue.py # Abertura/atualização/fechamento automático de Issues (`security`)
│   │   └── sync-pipeline-issue.py # Abertura/atualização/fechamento automático de Issues (`ci-failure`)
│   └── workflows/               # Pipelines CI/DevSecOps + DAST Live (OWASP ZAP)
│       ├── _reusable-go-devsecops.yml
│       ├── _reusable-python-devsecops.yml
│       ├── ci-auth-service.yml
│       ├── ci-evaluation-service.yml
│       ├── ci-flag-service.yml
│       ├── ci-targeting-service.yml
│       ├── ci-analytics-service.yml
│       └── dast-owasp-zap-live.yml
├── app/                         # Código-fonte, testes unitários, Dockerfiles e Docker Compose local
│   ├── auth-service/            # Go + handlers_test.go + Dockerfile multi-stage non-root
│   ├── evaluation-service/      # Go + evaluator_test.go + Dockerfile multi-stage non-root
│   ├── flag-service/            # Python + test_app.py + Dockerfile multi-stage non-root
│   ├── targeting-service/       # Python + test_app.py + Dockerfile multi-stage non-root
│   ├── analytics-service/       # Python + test_app.py + Dockerfile multi-stage non-root
│   ├── docker-compose.yml       # Laboratório local completo (9 contêineres com Floci)
│   └── scripts/                 # Scripts de validação local e E2E
├── gitops/                      # Repositório/pasta dedicada de manifestos Kubernetes (ArgoCD)
│   ├── base/                    # ExternalSecrets, DB Init Job, KEDA, HPA e Traefik Gateway API
│   ├── auth-service/            # Deployment (tag atualizada pelo CI) + Service porta 80
│   ├── flag-service/
│   ├── targeting-service/
│   ├── evaluation-service/
│   ├── analytics-service/
│   └── argocd/                  # AppProject, root-app e 6 Applications (auto-sync)
├── terraform/                   # Infraestrutura como Código modularizada (OpenTofu + Terragrunt)
│   ├── modules/aws/             # vpc, security-groups, eks (+ cluster-addons), rds, elasticache, sqs, dynamodb, ecr, budget, github-oidc, github-actions-config
│   ├── site/aws/fiap/fase3/     # Stage oficial Fase 3 (12 módulos em DAG + S3 use_lockfile)
│   └── tools/                   # bootstrap.sh e infra.sh
├── .agents/                     # Diretrizes e skills do squad de agentes
└── AGENTS.md                    # Guia operacional do projeto
```

---

## 🧱 Pilares Implementados

### 1. Infraestrutura como Código (`terraform/`)
- **100% via código:** VPC Multi-AZ (Subnets Públicas/Privadas, IGW, NAT Gateway e Route Tables), Security Groups, EKS com Managed Node Group Spot, **3x RDS PostgreSQL**, **ElastiCache Redis**, **SQS**, **DynamoDB (`ToggleMasterAnalytics`)**, **5x ECR (`IMMUTABLE` + Lifecycle Policy)** e **AWS Budget ($30 USD)**.
- **Estado Remoto Obrigatório:** `terraform.tfstate` armazenado em Bucket S3 criptografado (`AES256`), versionado, com acesso público bloqueado e lock nativo (`use_lockfile = true`).
- **IAM & AWS Academy:** Suporte completo a **IAM Roles dedicadas** (Conta Padrão — IRSA/OIDC, AWS Secrets Manager e GitHub Actions OIDC) com fallback opcional via variável `AWS_LAB_ROLE_ARN` para contas **AWS Academy (`LabRole`)**.
- **Add-ons Declarativos (`cluster-addons`):** Provisiona via providers Terraform `helm` e `kubernetes` o **Metrics Server**, **External Secrets Operator (ESO)**, **KEDA**, **Traefik v3 (Gateway API + AWS NLB)**, **ArgoCD** (com bootstrap automático App-of-Apps) e **OWASP DefectDojo** (`v3.6.0` com AWS NLB para ingestão pelo CI).
- Consulte mais detalhes em [terraform/README.md](terraform/README.md).

### 2. Pipeline CI & DevSecOps — SAST, SCA, OWASP, DAST & DefectDojo (`.github/workflows/`)
Cada um dos 5 microsserviços possui um workflow dedicado acionado em **Pull Request** e **Push na `master`**, com envio automático de todos os relatórios para o **OWASP DefectDojo** (`/api/v2/import-scan/`):

1. **Build & Unit Test:** `go test -v -race ./...` + build estático (Go) e `py_compile` + `pytest -v` (Python).
2. **Linter / Static Analysis:** `golangci-lint` (Go) e `flake8` (Python).
3. **Security Scan — SAST, SCA & OWASP (Bloqueante):**
   - **SCA (`Trivy fs`):** envia JSON ao DefectDojo (`Trivy Scan`) e bloqueia em `CRITICAL` (`exit-code: "1"`).
   - **SAST (`gosec` / `bandit`):** envia JSON ao DefectDojo (`Gosec Scanner` / `Bandit Scan`) e bloqueia em `HIGH`/`CRITICAL`.
   - **SAST OWASP Top 10 (`Semgrep`):** executa rulesets `p/owasp-top-ten` + `p/golang`/`p/python` enviando ao DefectDojo (`Semgrep JSON Report`).
   - **SCA OWASP (`OWASP Dependency-Check`):** executado automaticamente quando `NVD_API_KEY` está configurada, enviando ao DefectDojo (`Dependency Check Scan`).
4. **Docker Build, Container Scan, DAST (OWASP ZAP) & Push ECR:**
   - **Container Scan (`Trivy image`):** envia JSON ao DefectDojo (`Trivy Scan`) e bloqueia em `CRITICAL`.
   - **DAST Efêmero (`OWASP ZAP Baseline`):** sobe o contêiner recém-construído do microsserviço no runner, executa `zap-baseline.py` contra `http://127.0.0.1:80` e envia `zap-dast.xml` ao DefectDojo (`ZAP Scan`).
   - **DAST Live (`dast-owasp-zap-live.yml`):** workflow dedicado (`workflow_dispatch` + `schedule` noturno) executando `zaproxy/action-baseline@v0.15.0` contra o Load Balancer do EKS.
   - **Gestão Automática de Issues no GitHub:** Quando qualquer scanner detecta vulnerabilidades `CRITICAL`/`HIGH` (ou `MEDIUM`/`HIGH` no DAST), o pipeline cria ou atualiza uma Issue consolidada com labels `security` e `devsecops` (`[Security][SAST/SCA]` / `[Security][Container/DAST]`) e a fecha automaticamente quando a correção passa limpa.
   - **Push ECR:** login via **OIDC** (`AWS_ROLE_TO_ASSUME`) e push com tag imutável `v1.0.0-<short-sha>`.
5. **Atualização Automática do GitOps:** Atualiza a imagem em `gitops/<service>/deployment.yaml` e realiza commit na `master` com `[skip ci]` e controle de concorrência (`git pull --rebase`).
6. **Monitoramento de Falhas da Pipeline (Auto-Issue):** O job `6. Pipeline Status & Issue Sync` (`if: always()`) executa `.github/scripts/sync-pipeline-issue.py`: se qualquer estágio falhar (build, testes, lint, segurança, credenciais AWS/OIDC, push ECR ou update GitOps), abre ou atualiza automaticamente a Issue `[CI/CD] Falha na pipeline - <service>` (labels `ci-failure`, `bug`) com a tabela de estágios, steps com erro e mensagens capturadas da API do GitHub Actions; assim que uma execução posterior passar com sucesso, a Issue é comentada e **fechada automaticamente**.

### 3. Entrega Contínua (CD) & GitOps (`gitops/`)
- **Zero `kubectl apply` manual:** O ArgoCD monitora `gitops/argocd/apps` e sincroniza automaticamente `togglemaster-base` + os **5 microsserviços** (`prune: true`, `selfHeal: true`).
- **Zero Segredos no Git:** Credenciais de RDS, Redis e chaves de API ficam no **AWS Secrets Manager** e são sincronizadas em runtime via **ESO + IRSA** (`ExternalSecret`).
- **Hardening Kubernetes:** Todos os Deployments executam com `runAsNonRoot: true` (`UID 10001`), `readOnlyRootFilesystem: true`, `allowPrivilegeEscalation: false`, `capabilities.drop: ["ALL"]`, `requests`/`limits`, probes `/health` na porta `80` e `ignoreDifferences` em `/spec/replicas` para harmonia com **HPA** e **KEDA**.
- Consulte mais detalhes em [gitops/README.md](gitops/README.md).

---

## 🚀 Como Executar

### 1. Provisionar Infraestrutura AWS, ArgoCD, DefectDojo e Secrets do GitHub (100% Automatizado)
```bash
# 1. Instalar ferramentas mais recentes (OpenTofu, Terragrunt, direnv, AWS CLI) e criar bucket S3
cd terraform/tools
./bootstrap.sh

# 2. Configurar credenciais locais (arquivos ignorados pelo .gitignore)
cp ../site/.envrc_example ../site/.envrc
# Preencha GITHUB_TOKEN (PAT com permissão de Secrets/Variables) em terraform/site/.envrc
cp ../site/aws/fiap/.envrc_example ../site/aws/fiap/.envrc
# Preencha suas credenciais AWS em terraform/site/aws/fiap/.envrc

# 3. Planejar e aplicar o stage fase3 (12 módulos em DAG — provisiona AWS + ArgoCD + DefectDojo + Secrets no GitHub)
./infra.sh -e fiap -s fase3 -c plan
./infra.sh -e fiap -s fase3 -c apply --auto-approve
```

### 2. Sincronização Automática no GitHub Actions (Zero Etapa Manual)
Ao final do `./infra.sh -e fiap -s fase3 -c apply`, o módulo **`github-actions-config`** (provider `integrations/github`) cria e atualiza automaticamente no repositório `T0LED0/fiap`:
- **Secrets criados automaticamente:**
  - `AWS_ROLE_TO_ASSUME` (ARN da IAM Role OIDC gerada pelo módulo `github-oidc`)
  - `DEFECTDOJO_URL` (URL pública do AWS NLB do DefectDojo)
  - `DEFECTDOJO_API_KEY` (token da API v2 obtido automaticamente via `/api/v2/api-token-auth/`)
- **Variables criadas automaticamente:**
  - `AWS_REGION` (`us-east-2`)
  - `EKS_BASE_URL` (URL pública do AWS NLB do Traefik para o `dast-owasp-zap-live.yml`)
- **Única configuração única do repositório no GitHub:** habilitar **Read and write permissions** em *Settings → Actions → General → Workflow permissions* (e opcionalmente `NVD_API_KEY` para ativar o OWASP Dependency-Check).

### 3. Acessar ArgoCD e OWASP DefectDojo
```bash
# ArgoCD — senha inicial (usuário: admin) e túnel local (http://localhost:8080)
kubectl -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath='{.data.password}' | base64 -d && echo
kubectl port-forward svc/argocd-server -n argocd 8080:80

# OWASP DefectDojo — URL pública (NLB) e senha inicial (usuário: admin)
echo "http://$(kubectl get svc defectdojo-django -n defectdojo -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')"
kubectl -n defectdojo get secret defectdojo \
  -o jsonpath='{.data.DD_ADMIN_PASSWORD}' | base64 -d && echo
```

### 4. Validar Aplicações (EKS ou Laboratório Local)
```bash
# Teste E2E no cluster EKS via Load Balancer do Traefik
./app/scripts/test-app.sh

# Ou subir o laboratório local completo (9 contêineres com Floci emulando SQS/DynamoDB)
docker compose -f app/docker-compose.yml up --build -d
./app/scripts/validate-local.sh
```

### 5. Destruir Infraestrutura ao Finalizar os Testes (FinOps)
```bash
cd terraform/tools
./infra.sh -e fiap -s fase3 -c destroy --auto-approve
```

---

## 📚 Referências Adicionais

- **Infraestrutura IaC (Terraform/Terragrunt):** [terraform/README.md](terraform/README.md)
- **Manifestos GitOps & ArgoCD:** [gitops/README.md](gitops/README.md)
- **Guia de Agentes & Qualidade:** [AGENTS.md](AGENTS.md)
