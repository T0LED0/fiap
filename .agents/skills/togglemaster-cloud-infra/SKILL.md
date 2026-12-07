---
name: togglemaster-cloud-infra
description: >-
  Use esta skill para orientar o provisionamento 100% via Terraform/OpenTofu + Terragrunt da infraestrutura AWS da Fase 3 (VPC, EKS, 3x RDS, ElastiCache Redis, SQS, DynamoDB, 5x ECR, S3 Remote State com lock, IRSA, Secrets Manager e add-ons do cluster incluindo ArgoCD).
---

# ToggleMaster - Infraestrutura como Código (Terraform / AWS — Fase 3)

Esta skill guia o **Requisito Técnico 1** do Tech Challenge Fase 3: substituir integralmente a criação manual por código **Terraform/OpenTofu modularizado** com **estado remoto no S3**.

> **Filosofia:** *"Se não está no código, não existe."*

---

## 1. Matriz de Decisão: Ambiente de Nuvem (Terraform & IAM)

| Critério | Opção A: AWS Academy | Opção B: Conta Padrão / Pessoal (Adotada) |
| :--- | :--- | :--- |
| **IAM Roles / Policies** | Proibido criar via Terraform; usar `LabRole` existente | Criação completa de IAM Roles dedicadas via Terraform |
| **Configuração no Módulo EKS** | Informar `AWS_LAB_ROLE_ARN` (ou `data "aws_iam_role" "lab_role"`) | Deixar `lab_role_arn = ""` para roles dedicadas (`cluster-role` e `node-role`) |
| **IRSA / OIDC / ESO / KEDA** | Restrito (sem criação de OIDC Provider/Roles) | Totalmente habilitado (Zero Access Keys estáticas nos Pods e no GitHub Actions) |
| **ArgoCD no EKS** | Instalável via Helm no EKS existente | Provisionado via Terraform (`helm_release`) com exposição via Traefik/NLB |
| **Credenciais CLI** | `AWS_SESSION_TOKEN` expira a cada ~4h | IAM Access Keys ou OIDC GitHub Actions |

---

## 2. Requisito Obrigatório de Estado Remoto (S3 + Lock)

O arquivo `terraform.tfstate` **NUNCA** pode ficar local. Configurar no `terraform/site/aws/fiap/root.hcl`:

```hcl
remote_state {
  backend = "s3"

  generate = {
    path      = "backend.tf"
    if_exists = "overwrite"
  }

  config = {
    bucket       = local.bucket
    key          = "${local.relative_path}/terraform.tfstate"
    region       = local.region
    encrypt      = true
    use_lockfile = true
  }
}
```

- **Bucket S3:** Criado pelo `terraform/tools/1-prepare.sh` com versionamento, criptografia AES-256 e bloqueio de acesso público (`togglemaster-tfstate-<account_id>-<region>`).
- **State Lock:** Flag `use_lockfile = true` habilita lock nativo via arquivo `.tflock` no próprio S3 (sem custo adicional de DynamoDB para lock).

---

## 3. Módulos Terraform Obrigatórios (`terraform/modules/aws/`)

| Módulo | Recursos Provisionados | Observações Fase 3 |
| :--- | :--- | :--- |
| `vpc` | VPC, 2 Subnets Públicas, 2 Subnets Privadas, IGW, NAT Gateway e Route Tables | Tags `kubernetes.io/role/elb=1` e `internal-elb=1` |
| `security-groups` | SGs granulares para EKS Nodes, RDS (5432) e Redis (6379) | Isolamento estrito entre camadas |
| `eks` | Cluster EKS + Managed Node Group em subnets privadas (Spot dinâmico) | Suporta `lab_role_arn` (Academy) ou IAM Roles dedicadas |
| `rds` | **3 instâncias RDS PostgreSQL** (`auth_db`, `flags_db`, `targeting_db`) | `publicly_accessible = false`, `db.t3.micro`, senha gerada e salva no Secrets Manager |
| `elasticache` | **1 Cluster ElastiCache Redis** (`cache.t3.micro`) | Hot path de avaliação de flags |
| `sqs` | **1 Fila SQS Standard** (`togglemaster-events`) | Mensageria assíncrona `evaluation` → `analytics` |
| `dynamodb` | **1 Tabela DynamoDB** (`ToggleMasterAnalytics`, PK `event_id` String) | Billing `PAY_PER_REQUEST` |
| `ecr` | **5 Repositórios ECR** (`togglemaster/<service>`) | `scan_on_push = true`; tags por commit hash (`v1.0.0-<sha>`) |
| `budget` | AWS Budget ($30 USD) com alertas | Governança FinOps e apoio ao relatório de custos |
| `cluster-addons` / `argocd` | OIDC Provider, IRSA Role, AWS Secrets Manager, Metrics Server, ESO, KEDA, Traefik v3 e **ArgoCD** | Substitui o deploy imperativo de apps (`k8s-deploy`); apps passam a ser sincronizadas exclusivamente pelo ArgoCD |
| `github-oidc` *(recomendado)* | OIDC Provider + IAM Role para GitHub Actions fazer push no ECR | Elimina chaves AWS estáticas nos Secrets do GitHub |

---

## 4. Fluxo de Execução (Stage `fase3`)

```bash
# 1. Instalar ferramentas e garantir bucket S3 de state remoto
cd terraform/tools
./1-prepare.sh

# 2. Validar planejamento (capturar para o vídeo de demonstração!)
./2-terragrunt.sh -e fiap -s fase3 -c plan

# 3. Provisionar toda a infraestrutura e add-ons (incluindo ArgoCD)
./2-terragrunt.sh -e fiap -s fase3 -c apply --auto-approve

# 4. Destruir infraestrutura ao concluir demonstração (FinOps)
./2-terragrunt.sh -e fiap -s fase3 -c destroy --auto-approve
```

---

## 5. Checklist de Validação (Gate IaC — Fase 3)

- [ ] Nenhum arquivo `*.tfstate` local existe no repositório.
- [ ] Bucket S3 contém os states remotos de cada módulo e lock ativo (`use_lockfile = true`).
- [ ] `terragrunt run --all plan` executa sem erros e sem credenciais hardcoded.
- [ ] Todos os recursos obrigatórios (VPC, EKS, 3x RDS, Redis, SQS, DynamoDB, 5x ECR e ArgoCD) existem via código.
- [ ] Estimativa mensal simulada na **AWS Pricing Calculator** salva para o relatório de entrega.
