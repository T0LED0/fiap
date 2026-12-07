---
name: togglemaster-local-lab
description: >-
  Use esta skill para criar, validar e executar o ambiente local do ToggleMaster com Dockerfiles multi-stage otimizados e o app/docker-compose.yml contendo os 9 contêineres (5 microsserviços + 4 data stores com Floci), servindo como validação local antes de abrir Pull Requests para os pipelines DevSecOps da Fase 3.
---

# ToggleMaster - Laboratório Local (Docker & Compose)

Esta skill orienta a execução e validação do ambiente local dos **9 contêineres** do ToggleMaster em `app/docker-compose.yml`. Na **Fase 3**, o laboratório local continua essencial para testar alterações nos microsserviços, executar linters/testes unitários e validar o comportamento E2E antes de disparar os pipelines de CI/DevSecOps em Pull Requests.

## Arquitetura do Ambiente Local (9 Contêineres)

1. **`auth-service`** (Go, porta externa `8001` → interna `80`)
2. **`flag-service`** (Python/Flask, porta externa `8002` → interna `80`)
3. **`targeting-service`** (Python/Flask, porta externa `8003` → interna `80`)
4. **`evaluation-service`** (Go, porta externa `8004` → interna `80`)
5. **`analytics-service`** (Python/Worker SQS, porta externa `8005` → interna `80`)
6. **`auth-db`** (`postgres:15.19-alpine`, porta `5432`)
7. **`flags-targeting-db`** (`postgres:15.19-alpine` com `flags_db` e `targeting_db`, porta `5433`)
8. **`redis`** (`redis:7.4.11-alpine`, porta `6379`)
9. **`floci`** (`floci/floci:2.3.0-compat` — emulador AWS SQS & DynamoDB na porta `4566`, [floci.io](https://floci.io/))

---

## 1. Padrões de Dockerfile Multi-Stage (Anti-latest & Non-Root)

Todas as aplicações escutam internamente na **porta 80** (`ENV PORT=80`, `EXPOSE 80`) e utilizam **versões pinadas** (nunca `:latest`):

### Microsserviços Go (`app/auth-service`, `app/evaluation-service`)
- **Builder:** `golang:1.23.12-alpine` com compilação estática (`CGO_ENABLED=0 GOOS=linux go build -ldflags="-s -w" -o /app/server .`).
- **Runtime:** `alpine:3.20.10` executando como usuário não-root (`USER nonroot`), `ENV PORT=80`, `EXPOSE 80`.

### Microsserviços Python (`app/flag-service`, `app/targeting-service`, `app/analytics-service`)
- **Builder & Runtime:** `python:3.11.17-slim`, copiando apenas `site-packages` e código-fonte para o estágio final, executando com `USER appuser` e `gunicorn --bind 0.0.0.0:80`.

---

## 2. Estrutura do `app/docker-compose.yml`

- Localização: `app/docker-compose.yml`
- Comunicação inter-serviços na rede `togglemaster-net` via porta `80`:
  - `AUTH_SERVICE_URL: "http://auth-service:80"`
  - `FLAG_SERVICE_URL: "http://flag-service:80"`
  - `TARGETING_SERVICE_URL: "http://targeting-service:80"`
- Scripts de inicialização automática:
  - `app/scripts/local-db/init-flags-targeting.sh` (cria `flags_db` e `targeting_db`)
  - `app/scripts/local-floci/init-aws.sh` (cria fila SQS e tabela DynamoDB no boot do Floci)

---

## 3. Roteiro de Validação Local (Pré-PR Fase 3)

```bash
# 1. Subir a stack completa a partir da raiz do repositório
docker compose -f app/docker-compose.yml up --build -d

# 2. Confirmar que os 9 contêineres estão Up (healthy)
docker compose -f app/docker-compose.yml ps

# 3. Executar o validador E2E automatizado (/health 8001-8005 + Auth -> Flag -> Targeting -> Evaluation)
./app/scripts/validate-local.sh

# 4. (Recomendado na Fase 3) Validar linters e Trivy localmente antes de abrir PR
trivy fs --severity CRITICAL app/
```
