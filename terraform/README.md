# Infraestrutura OpenTofu / Terraform + Terragrunt — ToggleMaster (Fase 3)

Este diretório contém o código de **Infraestrutura como Código (IaC)** compatível com **OpenTofu / Terraform (>= 1.10)** e **Terragrunt** para provisionar integralmente a infraestrutura AWS exigida no **Tech Challenge Fase 3** (*"Se não está no código, não existe"*).

---

## 🏛️ Matriz de Recursos Provisionados (Stage `fase3`)

| Módulo / Recurso | Tipo / Engine | Serviço Destino | Responsabilidade Técnica |
| :--- | :--- | :--- | :--- |
| **`vpc`** | AWS VPC + Subnets Multi-AZ + IGW (NAT Gateway opcional) | Cluster EKS & Bancos | 2 Subnets públicas (`kubernetes.io/role/elb=1`), 2 privadas (`internal-elb=1`), Route Tables e `enable_nat_gateway = false` por padrão no lab (economiza ~\$36.50/mês mantendo RDS e Redis 100% privados). |
| **`security-groups`** | AWS Security Groups | EKS, RDS e Redis | Regras granulares entre EKS Nodes, PostgreSQL (5432) e Redis (6379). |
| **`eks`** | Kubernetes + Managed Node Group (2× Free Tier Spot: `c7i-flex.large`/`m7i-flex.large`) | Todos os 5 microsserviços | Cluster dinâmico `aws-fiap-fase3`, 2 nós Spot elegíveis ao AWS Free Plan (descoberta dinâmica `free_tier_only = true`) e suporte a **IAM Roles dedicadas** ou **`LabRole`**. |
| **`ecr`** | 5 Repositórios ECR (`IMMUTABLE` + Lifecycle `5` imagens) | Imagens Docker (CI) | 5 repositórios (`togglemaster/{auth,flag,targeting,evaluation,analytics}-service`) com `scan_on_push = true` e tags imutáveis (`v1.0.0-<sha>`). |
| **`rds`** | 3x PostgreSQL 15 (`db.t4g.micro`, Free Tier, privado) | `auth`, `flag`, `targeting` | 3 instâncias relacionais isoladas (`auth_db`, `flags_db`, `targeting_db`) em subnets privadas (Graviton2, menor custo). |
| **`elasticache`** | Redis 7 (`cache.t4g.micro`, Free Tier, privado) | `evaluation-service` | Cache em memória de sub-milissegundo (Graviton2, elegível ao Free Tier). |
| **`sqs`** | SQS Standard Queue | `evaluation` → `analytics` | Fila assíncrona desacoplada (`togglemaster-events`). |
| **`dynamodb`** | NoSQL On-Demand (`PAY_PER_REQUEST`) | `analytics-service` | Tabela `ToggleMasterAnalytics` com partition key `event_id` (String). |
| **`budget`** | AWS Budget (`$30 USD`) | Conta AWS | Alertas preventivos de custo (50%, 80%, 100% real e 100% previsto). |
| **`github-oidc`** | IAM OIDC Provider + Role `github-actions-ecr` | GitHub Actions → ECR | Autenticação OIDC Zero-Key com permissão de menor privilégio restrita aos 5 repositórios ECR (ignorado automaticamente se `AWS_LAB_ROLE_ARN` estiver definido). |
| **`cluster-addons`** | Providers `helm` + `kubernetes` + `external` + IRSA + Secrets Manager | Plataforma EKS, ArgoCD & SecOps | Provisiona de forma 100% declarativa: **AWS Secrets Manager**, **EKS OIDC/IRSA**, **Metrics Server**, **External Secrets Operator (ESO)**, **KEDA**, **Traefik v3 (único NLB do cluster)**, **ArgoCD** (ClusterIP em `/argocd`) e **OWASP DefectDojo** (ClusterIP em `/defectdojo` + geração automática do token API v2). |
| **`github-actions-config`** | Provider `integrations/github` | GitHub Actions (`T0LED0/fiap`) | Cria e atualiza automaticamente Secrets (`AWS_ROLE_TO_ASSUME` — ou credenciais temporárias no AWS Academy —, `DEFECTDOJO_URL`, `DEFECTDOJO_API_KEY`) e Variables (`AWS_REGION`, `EKS_BASE_URL`) no GitHub antes de qualquer build CI. |
| **`argocd-apps`** | Provider `helm` + gate Day-0 (`bootstrap-ecr-images.py`) | CI/ECR → ArgoCD App-of-Apps | Depende de `eks`, `ecr`, `cluster-addons` e `github-actions-config`. Por padrão (`AUTO_TRIGGER_CI=false`), sobe o ambiente limpo e registra `togglemaster-root` no ArgoCD (`togglemaster-base` sincroniza segredos do AWS Secrets Manager, ConfigMap, schemas dos 3 RDS e rotas Traefik) **sem disparar as pipelines de build de contêineres**, permitindo demonstrar no vídeo o disparo das pipelines e o deploy automático pelo ArgoCD no EKS (ou dispare automaticamente definindo `AUTO_TRIGGER_CI=true`). |

---

## 🔒 Backend Remoto S3 com State Lock Nativo (`use_lockfile = true`)

O `terraform.tfstate` **não fica local**. Tanto [terraform/site/root.hcl](site/root.hcl) quanto [terraform/site/aws/fiap/root.hcl](site/aws/fiap/root.hcl) geram automaticamente o `backend.tf` apontando para o bucket S3 criptografado (`togglemaster-tfstate-<account_id>-<region>`), com versionamento, bloqueio de acesso público e **`use_lockfile = true`** (lock nativo `.tflock` no S3 suportado por OpenTofu/Terraform >= 1.10).

---

## 📁 Estrutura de Diretórios

```text
terraform/
├── README.md                 # Este guia de uso
├── tools/                    # Scripts de automação
│   ├── bootstrap.sh          # Instala ferramentas (tofu >= 1.10, terragrunt, direnv, aws) e cria bucket S3
│   └── infra.sh              # Executa plan / apply / destroy via Terragrunt
├── site/                     # Configurações Terragrunt por ambiente/cloud
│   ├── root.hcl              # Configuração raiz (provider e backend S3 com use_lockfile)
│   └── aws/fiap/
│       ├── root.hcl          # Tags globais, descoberta dinâmica da conta e backend S3 com use_lockfile
│       ├── .envrc_example    # Modelo de variáveis AWS, GitHub OIDC e GitOps (nunca commitar .envrc)
│       └── fase3/            # Stage oficial da Fase 3 (13 módulos em DAG)
│           ├── account.hcl
│           ├── vpc/
│           ├── security-groups/
│           ├── eks/
│           ├── rds/
│           ├── elasticache/
│           ├── sqs/
│           ├── dynamodb/
│           ├── ecr/
│           ├── budget/
│           ├── github-oidc/
│           ├── cluster-addons/
│           ├── github-actions-config/
│           └── argocd-apps/  # Gate Day-0 (CI -> ECR -> GitOps) + App-of-Apps ArgoCD
└── modules/aws/              # Módulos Terraform reutilizáveis
    ├── vpc/
    ├── security-groups/
    ├── eks/
    │   ├── cluster-addons/   # Submódulo EKS: IRSA, Secrets Manager, Metrics Server, ESO, KEDA, Traefik v3, ArgoCD e DefectDojo
    │   └── argocd-apps/      # Submódulo pós-CI: garante imagens no ECR + ativa togglemaster-root no ArgoCD
    ├── ecr/
    ├── rds/
    ├── elasticache/
    ├── sqs/
    ├── dynamodb/
    ├── budget/
    ├── github-oidc/          # OIDC GitHub Actions -> ECR (Zero Access Keys)
    └── github-actions-config/ # Sincroniza Secrets/Variables (AWS_ROLE_TO_ASSUME, DEFECTDOJO_*, EKS_BASE_URL) no GitHub
```

---

## 🚀 Como Executar (Stage `fase3`)

### 1. Preparação do Ambiente e Bucket S3 de State Remoto
```bash
cd terraform/tools
./bootstrap.sh
```

### 2. Configuração de Credenciais e Variáveis Fase 3 (Fora do Git)
```bash
cp ../site/aws/fiap/.envrc_example ../site/aws/fiap/.envrc
# Preencha:
# - AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY, AWS_DEFAULT_REGION (e AWS_LAB_ROLE_ARN se AWS Academy)
# - GITHUB_REPOSITORY="T0LED0/fiap" (para criar a IAM Role OIDC do GitHub Actions)
# - GITOPS_REPO_URL="https://github.com/T0LED0/fiap.git" (para bootstrap automático do ArgoCD App-of-Apps)
# - ENABLE_DEFECTDOJO="true" / DEFECTDOJO_SERVICE_TYPE="ClusterIP" (OWASP DefectDojo via Traefik /defectdojo)
```

### 3. Execução via Terragrunt
```bash
# Menu interativo
./infra.sh

# Planejar criação (exibir no vídeo da Fase 3)
./infra.sh -e fiap -s fase3 -c plan

# Aplicar provisionamento completo (Infra + GitHub OIDC + Add-ons/ArgoCD)
./infra.sh -e fiap -s fase3 -c apply --auto-approve

# Destruir infraestrutura ao término dos testes (FinOps)
./infra.sh -e fiap -s fase3 -c destroy --auto-approve
```

### 4. Acesso Unificado via LoadBalancer do Traefik (ArgoCD, DefectDojo e Apps)
```bash
TRAEFIK_HOST="$(kubectl get svc traefik -n traefik -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')"

# ArgoCD UI (/argocd) e senha inicial (admin)
echo "http://${TRAEFIK_HOST}/argocd"
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d && echo

# OWASP DefectDojo (/defectdojo) e senha inicial (admin)
echo "http://${TRAEFIK_HOST}/defectdojo"
kubectl -n defectdojo get secret defectdojo -o jsonpath='{.data.DD_ADMIN_PASSWORD}' | base64 -d && echo

# Microsserviços ToggleMaster (via Traefik único)
echo "http://${TRAEFIK_HOST}/{auth-service,flag-service,targeting-service,evaluation-service,analytics-service}/health"
```
