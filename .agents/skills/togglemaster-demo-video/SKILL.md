---
name: togglemaster-demo-video
description: >-
  Use esta skill para orientar o roteiro de gravação do vídeo de demonstração (até 20 min) e a elaboração do relatório de entrega (.PDF ou .txt com estimativa de custos AWS) da Fase 3 do Tech Challenge da FIAP.
---

# ToggleMaster - Roteiro do Vídeo de Demonstração & Relatório (FIAP Fase 3)

O vídeo de demonstração (até **20 minutos**) e o relatório de entrega compõem a entrega oficial do **Tech Challenge Fase 3** (que corresponde a **90% da nota** de todas as disciplinas da fase).

> Consulte o roteiro completo com falas e comandos em `docs/entrega/roteiro-video-demo.md` e o template do relatório em `docs/entrega/relatorio-entrega-fase3.md`.

---

## ⏱️ Cronômetro & Blocos Obrigatórios do Edital (Até 20 Minutos)

### Bloco 1: Abertura & Infraestrutura como Código — IaC com Terraform (0:00 – 5:30)
- **Apresentação:** Nomes dos participantes e transição da Fase 2 (operação manual) para a Fase 3 (*"Se não está no código, não existe"*).
- **Código Terraform Modularizado:** Mostrar `terraform/modules/aws/` (VPC, Security Groups, EKS com suporte a LabRole/IAM dedicado, 3x RDS PostgreSQL, ElastiCache Redis, SQS, DynamoDB, 5x ECR e Add-ons/ArgoCD).
- **Backend Remoto S3:** Mostrar `terraform/site/aws/fiap/root.hcl` com `backend "s3"` + `use_lockfile = true` e exibir o arquivo `terraform.tfstate` armazenado no bucket S3 (comprovando que não está local).
- **Execução / Resultado AWS:** Mostrar `terraform plan` / `terraform apply` (ou via `2-terragrunt.sh`) e exibir os recursos criados no Console AWS (VPC, RDS, EKS, ECR, Secrets Manager).

### Bloco 2: Pipeline de Integração Contínua (CI) & DevSecOps — Falha e Correção (5:30 – 11:30)
- **Visão Geral dos 5 Workflows:** Exibir `.github/workflows/` com pipelines independentes para os 5 microsserviços rodando em Pull Request e Push na `main`.
- **Demonstração Obrigatória de Bloqueio de Segurança:**
  1. Inserir propositalmente uma vulnerabilidade crítica ou erro de segurança no código/dependência de um microsserviço (ex: dependência vulnerável para **Trivy SCA** ou falha SAST para **gosec/bandit**).
  2. Abrir PR / Push e mostrar o pipeline **FALHANDO (vermelho)** no estágio de **Security Scan**, impedindo o Docker Build & Push para o ECR.
  3. Corrigir o problema, fazer novo commit/merge na `main` e mostrar **todos os estágios passando (verde)**: Build & Unit Test → Linter → SAST & SCA → Docker Build & Trivy Container Scan → Push no ECR com tag de commit hash (`v1.0.0-<short-sha>`).

### Bloco 3: Entrega Contínua (CD) & GitOps — Atualização Automática de Tag (11:30 – 14:30)
- **Abandono do `kubectl apply` Manual:** Explicar a pasta dedicada `gitops/` contendo apenas manifestos Kubernetes (sem senhas hardcoded — uso de AWS Secrets Manager + ESO + IRSA).
- **Evidência do Commit Automático:** Mostrar o último job do pipeline CI atualizando automaticamente a tag da imagem (`v1.0.0-<short-sha>`) no arquivo `gitops/<service>/deployment.yaml` e exibindo o diff do commit no histórico Git.

### Bloco 4: ArgoCD em Ação & Validação Final no EKS (14:30 – 19:00)
- **Interface Web do ArgoCD:** Exibir o painel do ArgoCD gerenciando os **5 microsserviços** (`auth-service`, `flag-service`, `targeting-service`, `evaluation-service`, `analytics-service`).
- **Auto-Sync ao Vivo:** Mostrar o ArgoCD detectando o commit feito pelo pipeline, mudando o status para `OutOfSync` / `Progressing`, realizando o rolling update no EKS e convergindo para `Synced` e `Healthy` com a nova tag de imagem.
- **Validação E2E (Opcional Rápido):** Confirmar `kubectl get pods -n togglemaster` com a nova imagem e chamada HTTP no Load Balancer do Traefik.

### Bloco 5: Desafios, Decisões Arquiteturais, Custos AWS & Encerramento (19:00 – 20:00)
- Resumir brevemente os principais desafios (OIDC/IRSA, bloqueio DevSecOps, sincronização GitOps sem loop `[skip ci]`, gestão de segredos) e mencionar a estimativa de custos AWS anexada ao relatório.

---

## 📝 Checklist Obrigatório do Relatório de Entrega (`.PDF` ou `.txt`)

Conforme página 6 de `POSTECH - Tech Challenge - Fase 3.pdf`:
- [ ] **Nomes dos participantes** (e RMs / Discord do grupo).
- [ ] **Link da documentação** (repositório Git completo com Terraform, Workflows CI/CD e manifestos GitOps) **e link do vídeo** (YouTube não-listado ou público).
- [ ] **Breve resumo dos desafios encontrados e decisões tomadas** (Conta AWS Padrão vs Academy, S3 Remote State + `use_lockfile`, AWS Secrets Manager + ESO/IRSA, escolha das ferramentas SAST/SCA/Linter, Traefik Gateway API, GitOps + ArgoCD).
- [ ] **Print da estimativa de custos da AWS** (gerado na AWS Pricing Calculator cobrindo EKS, EC2 Spot, 3x RDS, ElastiCache, NAT Gateway, SQS, DynamoDB, ECR e S3).
