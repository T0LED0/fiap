---
name: togglemaster-devsecops-ci
description: >-
  Use esta skill para criar, configurar e validar os pipelines de Integração Contínua (CI) e DevSecOps (GitHub Actions) dos 5 microsserviços do ToggleMaster: Build & Unit Test, Linting, SCA (Trivy fs), SAST (gosec/bandit), regra de bloqueio CRITICAL, Docker Build & Container Scan (Trivy), push no ECR com commit hash e atualização automática do repositório GitOps.
---

# ToggleMaster - Pipeline CI & DevSecOps (GitHub Actions — Fase 3)

Esta skill guia o **Requisito Técnico 2** do Tech Challenge Fase 3: automação de build, testes, análise estática, varredura de vulnerabilidades bloqueante (SAST, SCA e Container Scan), publicação no Amazon ECR e atualização da tag GitOps para os **5 microsserviços**.

---

## 1. Estrutura dos Workflows (`.github/workflows/`)

Crie um workflow dedicado por microsserviço (podendo delegar lógica comum a workflows reutilizáveis `_reusable-go-ci.yml` e `_reusable-python-ci.yml` para evitar duplicação):

- `.github/workflows/ci-auth-service.yml` (Go)
- `.github/workflows/ci-evaluation-service.yml` (Go)
- `.github/workflows/ci-flag-service.yml` (Python)
- `.github/workflows/ci-targeting-service.yml` (Python)
- `.github/workflows/ci-analytics-service.yml` (Python)

### Gatilhos Obrigatórios:
```yaml
on:
  pull_request:
    branches: [main]
    paths:
      - "app/<service-name>/**"
      - ".github/workflows/ci-<service-name>.yml"
  push:
    branches: [main]
    paths:
      - "app/<service-name>/**"
      - ".github/workflows/ci-<service-name>.yml"
  workflow_dispatch:
```

---

## 2. Os 5 Estágios (Jobs) Obrigatórios

### Estágio 1: Build & Unit Test
- **Go (`auth-service`, `evaluation-service`):**
  ```bash
  go mod verify
  go test -v -race ./...
  CGO_ENABLED=0 GOOS=linux go build -o /tmp/server .
  ```
- **Python (`flag-service`, `targeting-service`, `analytics-service`):**
  ```bash
  pip install -r requirements.txt pytest
  pytest -v
  ```

### Estágio 2: Linter / Static Analysis
- **Go:** `golangci/golangci-lint-action` (usando `golangci-lint`).
- **Python:** `flake8` (ou `pylint`) sobre os módulos Python do serviço.

### Estágio 3: Security Scan (SAST & SCA) — Com Regra de Bloqueio
> **Regra Obrigatória do Edital:** Se uma vulnerabilidade **CRÍTICA (`CRITICAL`)** for encontrada, o pipeline **DEVE falhar e não prosseguir** para o build/push.

- **SCA (Software Composition Analysis — Dependências):**
  ```yaml
  - name: Trivy SCA (Filesystem Scan)
    uses: aquasecurity/trivy-action@ed142fd0673e97e23eac54620cfb913e5ce36c25 # v0.36.0
    with:
      scan-type: fs
      scan-ref: app/<service-name>
      scanners: vuln,secret
      severity: CRITICAL
      exit-code: "1"
      ignore-unfixed: true
  ```
- **SAST (Static Application Security Testing — Código-Fonte):**
  - **Go (`gosec`):**
    ```yaml
    - name: Run Gosec (SAST)
      uses: securego/gosec@v2.21.4
      with:
        args: -severity high -confidence medium ./...
    ```
  - **Python (`bandit`):**
    ```bash
    pip install bandit
    bandit -r app/<service-name> -ll -ii --severity-level high
    ```
  - *(Opcional complementar)*: SonarCloud gratuito como Quality Gate adicional.

### Estágio 4: Docker Build, Container Scan & Push para ECR
> Executado somente após aprovação dos estágios 1, 2 e 3. Em `pull_request`, faz o build + Container Scan sem publicar; em `push` na `main`, publica no ECR.

1. **Tag imutável com commit hash (obrigatório):**
   ```bash
   IMAGE_TAG="v1.0.0-${GITHUB_SHA::7}"
   ```
2. **Docker Build:** Constrói a imagem multi-stage a partir de `app/<service-name>/Dockerfile`.
3. **Container Scan com Trivy (Bloqueante em `CRITICAL`):**
   ```yaml
   - name: Trivy Container Image Scan
     uses: aquasecurity/trivy-action@ed142fd0673e97e23eac54620cfb913e5ce36c25 # v0.36.0
     with:
       image-ref: "${{ env.ECR_REGISTRY }}/togglemaster/<service-name>:${{ env.IMAGE_TAG }}"
       format: table
       severity: CRITICAL
       exit-code: "1"
       ignore-unfixed: true
   ```
4. **Login no AWS ECR & Push:**
   - Autenticação via `aws-actions/configure-aws-credentials` (preferencialmente via **OIDC IAM Role** `role-to-assume`, ou Secrets do repositório) + `aws-actions/amazon-ecr-login`.
   - Push da imagem com tag `v1.0.0-<short-sha>` (suporte multi-arch `linux/amd64,linux/arm64` quando o cluster usa nós Spot/Graviton ou `linux/amd64` conforme arquitetura do Node Group).

### Estágio 5: Atualização Automática no GitOps (somente `push` na `main`)
Após o push bem-sucedido no ECR, atualiza a imagem em `gitops/<service-name>/deployment.yaml`:
```bash
sed -i "s|image: .*togglemaster/${SERVICE}:.*|image: ${ECR_REGISTRY}/togglemaster/${SERVICE}:${IMAGE_TAG}|g" \
  "gitops/${SERVICE}/deployment.yaml"

git config user.name "github-actions[bot]"
git config user.email "github-actions[bot]@users.noreply.github.com"
git add "gitops/${SERVICE}/deployment.yaml"
git commit -m "chore(gitops): bump ${SERVICE} image to ${IMAGE_TAG} [skip ci]"
git push origin main
```

---

## 3. Roteiro para Demonstração de Falha & Correção no Vídeo (Obrigatório)

O edital exige mostrar o pipeline **falhando no passo de segurança** e depois **passando após correção**:

1. **Cenário A (SAST — Go ou Python):** Inserir credencial hardcoded ou chamada insegura (ex: `subprocess.Popen(..., shell=True)` em Python para acionar `bandit` HIGH, ou `md5`/SQL concat em Go para acionar `gosec`), abrir PR/Push e mostrar o job **Security Scan** bloqueando o pipeline (vermelho) e impedindo o Docker Build & Push.
2. **Cenário B (SCA — Dependência Vulnerável):** Pinagem de dependência com CVE `CRITICAL` conhecida (ex: versão antiga de biblioteca Go ou Python) → **Trivy fs** retorna `exit code 1` e interrompe o pipeline.
3. **Correção:** Remover o código/dependência vulnerável, realizar novo commit → todos os estágios passam (verde), imagem é enviada ao ECR com `v1.0.0-<short-sha>` e a tag é atualizada automaticamente em `gitops/`.

---

## 4. Checklist de Validação (Gate DevSecOps)

- [ ] Os 5 microsserviços possuem workflows ativos em `.github/workflows/`.
- [ ] Pipelines rodam em Pull Request e em Push na `main`.
- [ ] Todos executam: Build & Unit Test, Linter, SCA (`Trivy fs`), SAST (`gosec`/`bandit`) e Container Scan (`Trivy image`).
- [ ] Vulnerabilidade `CRITICAL` comprovadamente falha o pipeline antes do push no ECR.
- [ ] Imagens no ECR utilizam tag com commit hash (`v1.0.0-<sha>`), nunca `:latest`.
- [ ] Commit automático do CI atualiza `gitops/<service>/deployment.yaml` sem loop infinito (`[skip ci]` + filtro `paths:`).
