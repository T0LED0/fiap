---
name: togglemaster-scalability-test
description: >-
  Use esta skill para configurar, auditar e validar a escalabilidade operacional (HPA por CPU no evaluation-service e KEDA por SQS no analytics-service) no cluster EKS gerenciado via GitOps na Fase 3.
---

# ToggleMaster - Escalabilidade Operacional (HPA & KEDA no EKS — Fase 3)

Na **Fase 3**, os manifestos de autoscaling (`98-hpa.yaml` e `97-keda-scaledobject.yaml`) passam a ser versionados no diretório **`gitops/base/`** e sincronizados automaticamente pelo **ArgoCD**, mantendo a resiliência elástica herdada da Fase 2 sem intervenção manual via `kubectl apply`.

---

## 1. Estratégias de Autoscaling (Versionadas em `gitops/base/`)

### A. HPA para `evaluation-service` (CPU — Hot Path HTTP)
- Alvo: `Deployment/evaluation-service` (`minReplicas: 1`, `maxReplicas: 5`, meta `70%` CPU).
- `behavior.scaleDown.stabilizationWindowSeconds: 30` para retorno rápido em demonstrações.

### B. KEDA `ScaledObject` para `analytics-service` (Orientado a Eventos SQS via IRSA)
- Alvo: `Deployment/analytics-service` monitorando a fila SQS `togglemaster-events`.
- Autenticação via `identityOwner: operator` (IRSA do `keda-operator`, sem chaves AWS estáticas).
- Escala automaticamente conforme `queueLength: "5"` e reduz de volta após `cooldownPeriod: 30`.

*(Contingência AWS Academy)*: Caso executado sem IRSA/KEDA, manter HPA baseado em CPU (`averageUtilization: 60`) no `analytics-service`.

---

## 2. Validação Pós-Sync do ArgoCD

Após o **ArgoCD** sincronizar `gitops/` no cluster EKS, valide a saúde do autoscaling e o fluxo de dados até o DynamoDB:

```bash
# Validador automatizado (Metrics Server, HPA, KEDA ScaledObject e DynamoDB)
./.agents/skills/togglemaster-scalability-test/scripts/validate-scalability.sh togglemaster
```

### Smoke Test de Carga (Opcional para Validação Operacional)
```bash
# Monitoramento em tempo real
watch -n 2 "kubectl get hpa,scaledobject,pods -n togglemaster"

# Carga HTTP no evaluation-service via Load Balancer Traefik
hey -z 25s -c 30 "http://<LOAD_BALANCER_DNS>/evaluate?user_id=load-test-user&flag_name=dark-mode"

# Verificação de contagem no DynamoDB
aws dynamodb scan --table-name ToggleMasterAnalytics --select "COUNT"
```
