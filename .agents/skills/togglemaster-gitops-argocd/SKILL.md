---
name: togglemaster-gitops-argocd
description: >-
  Use esta skill para estruturar a pasta/repositório GitOps do ToggleMaster, instalar e configurar o ArgoCD no EKS via Terraform/Helm, definir Applications com sync automático (prune/selfHeal) e demonstrar o ciclo completo CI -> GitOps -> ArgoCD UI.
---

# ToggleMaster - Entrega Contínua (CD) & GitOps com ArgoCD (Fase 3)

Esta skill guia o **Requisito Técnico 3** do Tech Challenge Fase 3: eliminar completamente o deploy manual (`kubectl apply`) e adotar **GitOps** com **ArgoCD** gerenciando os 5 microsserviços no EKS.

---

## 1. Estrutura da Pasta de GitOps (`gitops/`)

Seguindo o edital (*"Crie um repositório separado ou uma pasta separada no monorepo contendo apenas os manifestos Kubernetes ou Helm Charts"*), organize `gitops/` na raiz do repositório:

```text
gitops/
├── base/
│   ├── 00-namespace.yaml          # Namespace togglemaster + ServiceAccount IRSA
│   ├── 01-external-secrets.yaml   # SecretStore + ExternalSecret (AWS Secrets Manager)
│   ├── 02-configmaps.yaml         # URLs internas, SQS, DynamoDB, AWS_REGION
│   ├── 03-db-init-job.yaml        # Job de inicialização dos schemas SQL nos 3 RDS
│   ├── 97-keda-scaledobject.yaml  # ScaledObject KEDA para analytics-service (SQS)
│   ├── 98-hpa.yaml                # HPA por CPU para evaluation-service
│   └── 99-routing.yaml            # Traefik Gateway API (HTTPRoute) + Ingress
├── auth-service/
│   ├── deployment.yaml            # Tag atualizada automaticamente pelo CI (v1.0.0-<sha>)
│   └── service.yaml
├── flag-service/
│   ├── deployment.yaml
│   └── service.yaml
├── targeting-service/
│   ├── deployment.yaml
│   └── service.yaml
├── evaluation-service/
│   ├── deployment.yaml
│   └── service.yaml
├── analytics-service/
│   ├── deployment.yaml
│   └── service.yaml
└── argocd/
    ├── project-togglemaster.yaml  # AppProject restringindo namespaces/destinos
    └── apps/
        ├── base-app.yaml          # Sync da base (Namespace, ESO, ConfigMap, Routing)
        ├── auth-service-app.yaml
        ├── flag-service-app.yaml
        ├── targeting-service-app.yaml
        ├── evaluation-service-app.yaml
        └── analytics-service-app.yaml
```

> **Dica para o Vídeo:** Ter **1 `Application` por microsserviço** (padrão *App of Apps* ou 5 cards individuais na UI do ArgoCD) torna a demonstração visualmente impecável: a banca vê claramente os 5 microsserviços com status `Synced` e `Healthy`, além de destacar apenas o card do serviço atualizado entrando em `Progressing` → `Synced`!

---

## 2. Instalação do ArgoCD no Cluster EKS

### Opção Recomendada: Via Terraform (Provider `helm`)
```hcl
resource "helm_release" "argocd" {
  name             = "argocd"
  repository       = "https://argoproj.github.io/argo-helm"
  chart            = "argo-cd"
  version          = "7.7.16"
  namespace        = "argocd"
  create_namespace = true

  set {
    name  = "server.extraArgs[0]"
    value = "--insecure" # Quando TLS é terminado no Traefik/LB ou acesso via port-forward
  }
}
```

### Opção Alternativa: Via Helm CLI
```bash
helm repo add argo https://argoproj.github.io/argo-helm
helm repo update
helm upgrade --install argocd argo/argo-cd \
  --namespace argocd --create-namespace \
  --version 7.7.16 \
  --set server.extraArgs="{--insecure}" \
  --wait
```

### Acesso à Interface Web do ArgoCD:
```bash
# Obter senha inicial do usuário admin
kubectl -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath="{.data.password}" | base64 -d && echo

# Acesso seguro local via port-forward (ou via Traefik IngressRoute dedicado)
kubectl port-forward svc/argocd-server -n argocd 8080:80
# Abrir: http://localhost:8080
```

---

## 3. Manifesto `Application` com Sync Automático

Exemplo para um microsserviço (`gitops/argocd/apps/evaluation-service-app.yaml`):

```yaml
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: evaluation-service
  namespace: argocd
spec:
  project: togglemaster
  source:
    repoURL: https://github.com/<ORG>/<REPO>.git
    targetRevision: main
    path: gitops/evaluation-service
  destination:
    server: https://kubernetes.default.svc
    namespace: togglemaster
  syncPolicy:
    automated:
      prune: true
      selfHeal: true
    syncOptions:
      - CreateNamespace=true
```

- **`prune: true`:** Remove do cluster recursos deletados do Git.
- **`selfHeal: true`:** Reverte automaticamente qualquer alteração manual (`kubectl edit`/`kubectl apply` indevido), garantindo a regra *"Se não está no código, não existe"*.

---

## 4. Integração CI → GitOps → ArgoCD

1. Desenvolvedor faz merge de PR na branch `main` alterando `app/evaluation-service/`.
2. Pipeline CI (`ci-evaluation-service.yml`) executa Build/Test, Lint, SCA/SAST, Container Scan e faz push da imagem `v1.0.0-<short-sha>` no Amazon ECR.
3. Último job do CI atualiza `image:` em `gitops/evaluation-service/deployment.yaml` e faz commit na `main` com `[skip ci]`.
4. ArgoCD detecta o novo commit (polling padrão 3 min ou webhook/refresh instantâneo), exibe o diff na UI e realiza o rolling update automático no EKS.
5. `kubectl get pods -n togglemaster` e a UI do ArgoCD confirmam a nova imagem em execução (`Synced` + `Healthy`).

---

## 5. Checklist de Validação (Gate GitOps)

- [ ] Pasta `gitops/` contém apenas manifestos Kubernetes limpos (zero senhas em texto puro ou Base64).
- [ ] ArgoCD está rodando saudável no namespace `argocd`.
- [ ] Todos os 5 microsserviços aparecem na UI do ArgoCD como `Synced` e `Healthy`.
- [ ] Alteração na tag da imagem em `gitops/<service>/deployment.yaml` dispara rolling update automático sem intervenção manual.
- [ ] Alteração manual de teste (`selfHeal`) é revertida automaticamente pelo ArgoCD.
