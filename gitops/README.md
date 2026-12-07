# 🚀 GitOps & ArgoCD — ToggleMaster (Fase 3)

Este diretório isola **exclusivamente os manifestos Kubernetes e definições do ArgoCD** dos 5 microsserviços do ToggleMaster, seguindo a diretriz da Fase 3 (*"Se não está no código, não existe"* — zero `kubectl apply` manual de aplicações e zero credenciais em texto puro ou Base64).

---

## 📁 Estrutura de Diretórios

```text
gitops/
├── base/                           # Infraestrutura lógica do namespace togglemaster
│   ├── 01-external-secrets.yaml    # SecretStore + ExternalSecret (AWS Secrets Manager via IRSA)
│   ├── 03-db-init-job.yaml         # Hook PostSync idempotente para criar schemas nos 3 RDS
│   ├── 97-keda-scaledobject.yaml   # KEDA SQS (resolve queueURLFromEnv: AWS_SQS_URL sem hardcode)
│   ├── 98-hpa.yaml                 # HPA por CPU para evaluation-service (scale-down em 30s)
│   └── 99-routing.yaml             # Traefik v3 Gateway API (HTTPRoute) + Middleware + Ingress
├── auth-service/                   # Deployment (tag atualizada pelo CI) + Service porta 80
├── flag-service/                   # Deployment + Service porta 80
├── targeting-service/              # Deployment + Service porta 80
├── evaluation-service/             # Deployment (IRSA) + Service porta 80
├── analytics-service/              # Deployment (IRSA) + Service porta 80
└── argocd/
    ├── project-togglemaster.yaml   # AppProject restringindo repositórios e namespaces destino
    ├── root-app.yaml               # App-of-Apps apontando para gitops/argocd/apps
    └── apps/                       # 1 Application por microsserviço + base (prune + selfHeal)
        ├── base-app.yaml
        ├── auth-service-app.yaml
        ├── flag-service-app.yaml
        ├── targeting-service-app.yaml
        ├── evaluation-service-app.yaml
        └── analytics-service-app.yaml
```

---

## 🔗 Repositório Git Configurado (`repoURL`)

Os manifestos em `gitops/argocd/` já estão configurados para o repositório oficial do projeto:
- **`https://github.com/T0LED0/fiap.git`** (branch `master`)

Caso precise apontar para outro fork/repositório:

```bash
REPO_URL="https://github.com/<SEU_ORG>/<SEU_REPO>.git"
find gitops/argocd -name "*.yaml" -exec sed -i '' "s|https://github.com/T0LED0/fiap.git|${REPO_URL}|g" {} +
```

*(Em Linux, remova o `''` após `-i`.)*

---

## ⚡ Como o Ciclo CI → GitOps → ArgoCD Funciona

1. **Terraform (`cluster-addons`):** Provisiona o EKS OIDC/IRSA, AWS Secrets Manager (`fiap-fase3-togglemaster-secrets`), `Namespace togglemaster`, `ServiceAccount togglemaster-sa`, `ConfigMap togglemaster-config`, Metrics Server, ESO, KEDA, Traefik v3 e **ArgoCD** (com bootstrap automático do `togglemaster-root` quando `GITOPS_REPO_URL` é informado).
2. **Bootstrap Alternativo (caso `GITOPS_REPO_URL` não tenha sido passado no Terraform):**
   ```bash
   kubectl apply -f gitops/argocd/project-togglemaster.yaml
   kubectl apply -f gitops/argocd/root-app.yaml
   ```
3. **Ordem de Sincronização (Sync Waves):**
   - `wave -1`: `togglemaster-base` (ESO sincroniza `togglemaster-secrets`, DB Init Job cria tabelas nos 3 RDS, Traefik/HPA/KEDA são criados).
   - `wave 0`: `auth-service`
   - `wave 1`: `flag-service` e `targeting-service`
   - `wave 2`: `evaluation-service` e `analytics-service` (com `ignoreDifferences` em `/spec/replicas` para não conflitar com HPA/KEDA).
4. **Atualização Automática pelo CI:** Ao realizar push na `master`, cada pipeline em `.github/workflows/` envia a nova imagem `v1.0.0-<short-sha>` para o Amazon ECR e atualiza automaticamente a linha `image:` no `gitops/<service>/deployment.yaml` correspondente (`[skip ci]`).
5. **Reconciliação Automática (ArgoCD):** O ArgoCD detecta o commit no Git e realiza o rolling update no EKS automaticamente (`prune: true`, `selfHeal: true`).

---

## 🌐 Acesso à Interface Web do ArgoCD

```bash
# Senha inicial do usuário 'admin'
kubectl -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath='{.data.password}' | base64 -d && echo

# Port-forward local seguro -> http://localhost:8080
kubectl port-forward svc/argocd-server -n argocd 8080:80
```
