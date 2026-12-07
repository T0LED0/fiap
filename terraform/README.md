# Infraestrutura OpenTofu / Terraform + Terragrunt — ToggleMaster (Fase 3)

Este diretório contém o código de **Infraestrutura como Código (IaC)** compatível com **OpenTofu / Terraform (>= 1.10)** e **Terragrunt** para provisionar integralmente a infraestrutura AWS exigida no **Tech Challenge Fase 3** (*"Se não está no código, não existe"*).

---

## 🏛️ Matriz de Recursos Provisionados (Stage `fase3`)

| Módulo / Recurso | Tipo / Engine | Serviço Destino | Responsabilidade Técnica |
| :--- | :--- | :--- | :--- |
| **`vpc`** | AWS VPC + Subnets Multi-AZ + IGW + NAT Gateway | Cluster EKS & Bancos | 2 Subnets públicas (`kubernetes.io/role/elb=1`), 2 privadas (`internal-elb=1`), Route Tables e NAT Gateway único. |
| **`security-groups`** | AWS Security Groups | EKS, RDS e Redis | Regras granulares entre EKS Nodes, PostgreSQL (5432) e Redis (6379). |
| **`eks`** | Kubernetes + Managed Node Group (Spot) | Todos os 5 microsserviços | Suporte a **IAM Roles dedicadas** (Conta Padrão — Opção B) ou **`LabRole`** via `AWS_LAB_ROLE_ARN` (AWS Academy — Opção A). |
| **`ecr`** | 5 Repositórios ECR (`IMMUTABLE` + Lifecycle) | Imagens Docker (CI) | 5 repositórios (`togglemaster/{auth,flag,targeting,evaluation,analytics}-service`) com `scan_on_push = true` e tags imutáveis (`v1.0.0-<sha>`). |
| **`rds`** | 3x PostgreSQL 15 (`db.t3.micro`, privado) | `auth`, `flag`, `targeting` | 3 instâncias relacionais isoladas (`auth_db`, `flags_db`, `targeting_db`) em subnets privadas. |
| **`elasticache`** | Redis 7 (`cache.t3.micro`, privado) | `evaluation-service` | Cache em memória de sub-milissegundo para o hot path de avaliação. |
| **`sqs`** | SQS Standard Queue | `evaluation` → `analytics` | Fila assíncrona desacoplada (`togglemaster-events`). |
| **`dynamodb`** | NoSQL On-Demand (`PAY_PER_REQUEST`) | `analytics-service` | Tabela `ToggleMasterAnalytics` com partition key `event_id` (String). |
| **`budget`** | AWS Budget (`$30 USD`) | Conta AWS | Alertas preventivos de custo (50%, 80%, 100% real e 100% previsto). |
| **`github-oidc`** | IAM OIDC Provider + Role `github-actions-ecr` | GitHub Actions → ECR | Autenticação OIDC Zero-Key com permissão de menor privilégio restrita aos 5 repositórios ECR (ignorado automaticamente se `AWS_LAB_ROLE_ARN` estiver definido). |
| **`cluster-addons`** | Providers `helm` + `kubernetes` + IRSA + Secrets Manager | Plataforma EKS & GitOps | Provisiona de forma 100% declarativa: **AWS Secrets Manager**, **EKS OIDC/IRSA**, **Metrics Server**, **External Secrets Operator (ESO)**, **KEDA**, **Traefik v3 (Gateway API + NLB)**, **ArgoCD** e bootstrap opcional do App-of-Apps (`argocd-apps`). |

---

## 🔒 Backend Remoto S3 com State Lock Nativo (`use_lockfile = true`)

O `terraform.tfstate` **não fica local**. Tanto [terraform/site/root.hcl](site/root.hcl) quanto [terraform/site/aws/fiap/root.hcl](site/aws/fiap/root.hcl) geram automaticamente o `backend.tf` apontando para o bucket S3 criptografado (`togglemaster-tfstate-<account_id>-<region>`), com versionamento, bloqueio de acesso público e **`use_lockfile = true`** (lock nativo `.tflock` no S3 suportado por OpenTofu/Terraform >= 1.10).

---

## 📁 Estrutura de Diretórios

```text
terraform/
├── README.md                 # Este guia de uso
├── tools/                    # Scripts de automação
│   ├── 1-prepare.sh          # Instala ferramentas (tofu >= 1.10, terragrunt, direnv, aws) e cria bucket S3
│   └── 2-terragrunt.sh       # Executa plan / apply / destroy via Terragrunt
├── site/                     # Configurações Terragrunt por ambiente/cloud
│   ├── root.hcl              # Configuração raiz (provider e backend S3 com use_lockfile)
│   └── aws/fiap/
│       ├── root.hcl          # Tags globais, descoberta dinâmica da conta e backend S3 com use_lockfile
│       ├── .envrc_example    # Modelo de variáveis AWS, GitHub OIDC e GitOps (nunca commitar .envrc)
│       └── fase3/            # Stage oficial da Fase 3 (11 módulos em DAG)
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
│           └── cluster-addons/
└── modules/aws/              # Módulos Terraform reutilizáveis
    ├── vpc/
    ├── security-groups/
    ├── eks/
    ├── ecr/
    ├── rds/
    ├── elasticache/
    ├── sqs/
    ├── dynamodb/
    ├── budget/
    ├── github-oidc/          # OIDC GitHub Actions -> ECR (Zero Access Keys)
    └── cluster-addons/       # IRSA, Secrets Manager, Metrics Server, ESO, KEDA, Traefik v3 e ArgoCD
```

---

## 🚀 Como Executar (Stage `fase3`)

### 1. Preparação do Ambiente e Bucket S3 de State Remoto
```bash
cd terraform/tools
./1-prepare.sh
```

### 2. Configuração de Credenciais e Variáveis Fase 3 (Fora do Git)
```bash
cp ../site/aws/fiap/.envrc_example ../site/aws/fiap/.envrc
# Preencha:
# - AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY, AWS_DEFAULT_REGION (e AWS_LAB_ROLE_ARN se AWS Academy)
# - GITHUB_REPOSITORY="owner/repo" (para criar a IAM Role OIDC do GitHub Actions)
# - GITOPS_REPO_URL="https://github.com/owner/repo.git" (para bootstrap automático do ArgoCD App-of-Apps)
```

### 3. Execução via Terragrunt
```bash
# Menu interativo
./2-terragrunt.sh

# Planejar criação (exibir no vídeo da Fase 3)
./2-terragrunt.sh -e fiap -s fase3 -c plan

# Aplicar provisionamento completo (Infra + GitHub OIDC + Add-ons/ArgoCD)
./2-terragrunt.sh -e fiap -s fase3 -c apply --auto-approve

# Destruir infraestrutura ao término dos testes (FinOps)
./2-terragrunt.sh -e fiap -s fase3 -c destroy --auto-approve
```

### 4. Acesso à UI do ArgoCD após o `apply`
```bash
# Obter senha inicial do usuário admin
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d && echo

# Abrir túnel local seguro para a interface do ArgoCD (http://localhost:8080)
kubectl port-forward svc/argocd-server -n argocd 8080:80
```
