---
name: togglemaster-k8s-deploy
description: >-
  Use esta skill para estruturar e auditar os manifestos Kubernetes GitOps dos 5 microsserviços do ToggleMaster no EKS (Deployments com tags por commit SHA, Services ClusterIP porta 80, Probes /health, AWS Secrets Manager + ESO/IRSA, ConfigMaps e Traefik Gateway API), sincronizados via ArgoCD.
---

# ToggleMaster - Manifestos Kubernetes & Add-ons EKS (Fase 3 — GitOps)

Esta skill orienta a padronização e auditoria dos manifestos Kubernetes em `gitops/` e dos add-ons base do cluster EKS na **Fase 3**.

> **Mudança Crítica da Fase 3:** O deploy manual via `kubectl apply` local está **abolido**. Os add-ons de plataforma (Metrics Server, ESO, KEDA, Traefik v3 e ArgoCD) são provisionados via **Terraform/Helm**, e os manifestos das aplicações em `gitops/` são sincronizados exclusivamente pelo **ArgoCD** (veja também a skill `togglemaster-gitops-argocd`).

---

## 1. Add-ons de Plataforma do Cluster EKS (Provisionados via Terraform/Helm)

1. **Metrics Server:** Pré-requisito de métricas de CPU/Memória para o HPA (`kubectl top nodes`).
2. **External Secrets Operator (ESO) + IRSA:** Sincroniza credenciais de RDS, Redis e chaves de API diretamente do **AWS Secrets Manager** para o Secret `togglemaster-secrets` em runtime — **zero senhas em texto puro ou Base64 no Git**.
3. **KEDA (Event-Driven Autoscaler):** Escala o `analytics-service` sob demanda lendo a fila SQS via IRSA (sem Access Keys estáticas).
4. **Traefik Controller v3 + Kubernetes Gateway API:** Substitui o descontinuado `ingress-nginx`, operando atrás de um AWS NLB em modo híbrido (`HTTPRoute` + `Ingress`).
5. **ArgoCD:** Motor GitOps que monitora `gitops/` e reconcilia automaticamente os 5 microsserviços no namespace `togglemaster`.

---

## 2. Padrões Obrigatórios dos Manifestos (`gitops/`)

Todos os manifestos de aplicação versionados em `gitops/` devem respeitar rigorosamente:

1. **Namespace Dedicado:** `togglemaster`, com `ServiceAccount` `togglemaster-sa` anotado com `eks.amazonaws.com/role-arn` (IRSA).
2. **Imagem com Tag Imutável (Commit SHA):** Atualizada automaticamente pelo pipeline CI no formato `<ECR_REGISTRY>/togglemaster/<service>:v1.0.0-<short-sha>` (nunca `:latest`).
3. **Resource Requests & Limits Obrigatórios:**
   ```yaml
   resources:
     requests:
       cpu: "100m"
       memory: "128Mi"
     limits:
       cpu: "500m"
       memory: "256Mi"
   ```
4. **Porta Interna 80 & Health Probes (`/health`):**
   ```yaml
   ports:
     - containerPort: 80
       name: http
   livenessProbe:
     httpGet:
       path: /health
       port: 80
     initialDelaySeconds: 10
     periodSeconds: 15
   readinessProbe:
     httpGet:
       path: /health
       port: 80
     initialDelaySeconds: 5
     periodSeconds: 10
   ```
5. **Segredos via ExternalSecret (AWS Secrets Manager):**
   - Nunca commitar `kind: Secret` com valores Base64 no diretório `gitops/`.
   - Utilizar `SecretStore` (`aws-secretsmanager`) + `ExternalSecret` (`togglemaster-external-secret`) referenciando o cofre do AWS Secrets Manager via IRSA.
6. **Services ClusterIP na Porta 80:** Comunicação interna via CoreDNS (`http://auth-service.togglemaster.svc.cluster.local:80`, `http://flag-service:80`, `http://targeting-service:80`).
7. **Roteamento Externo (Traefik Gateway API + Ingress):**
   - `HTTPRoute` (`togglemaster-httproute`) e `Ingress` (`togglemaster-ingress`) roteando `/admin/keys`, `/validate`, `/flags`, `/rules`, `/evaluate` e `/analytics` para os backends na porta `80`.

---

## 3. Auditoria Automatizada

Execute o script de validação para auditar o cluster após o sync do ArgoCD:

```bash
./.agents/skills/togglemaster-k8s-deploy/scripts/validate-k8s.sh togglemaster
```

Verifica automaticamente:
- Existência do namespace `togglemaster`.
- `requests`/`limits` e probes `/health` na porta `80` nos 5 Deployments.
- `Service` ClusterIP na porta `80` para cada microsserviço.
- Status do `HTTPRoute` / `Ingress` e hostname do Load Balancer AWS provisionado pelo Traefik.
