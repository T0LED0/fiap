data "aws_caller_identity" "current" {}

resource "terraform_data" "generated_keys" {
  input = {
    master_key      = "tm_master_${replace(uuid(), "-", "")}"
    service_api_key = "tm_svc_${replace(uuid(), "-", "")}"
  }

  lifecycle {
    ignore_changes = [input]
  }
}

locals {
  rendered_dir    = "${path.module}/.rendered-k8s"
  secret_name     = "${var.project_name}-${var.environment}-togglemaster-secrets"
  master_key      = var.master_key != "" ? var.master_key : terraform_data.generated_keys.output.master_key
  service_api_key = var.service_api_key != "" ? var.service_api_key : terraform_data.generated_keys.output.service_api_key
  oidc_issuer_url = var.cluster_oidc_issuer_url
  oidc_issuer     = replace(local.oidc_issuer_url, "https://", "")
}

# -----------------------------------------------------------------------------
# 0. OIDC Provider & IAM Role para Service Accounts (IRSA — Zero Access Keys)
# -----------------------------------------------------------------------------
resource "aws_iam_openid_connect_provider" "eks" {
  url             = local.oidc_issuer_url
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = ["9e99a48a9960b14926bb7f3b02e22da2b0ab7280"]
}

resource "aws_iam_role" "irsa_workload" {
  name = "${var.project_name}-${var.environment}-workload-irsa-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = aws_iam_openid_connect_provider.eks.arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "${local.oidc_issuer}:aud" = "sts.amazonaws.com"
          }
          StringLike = {
            "${local.oidc_issuer}:sub" = [
              "system:serviceaccount:togglemaster:togglemaster-sa",
              "system:serviceaccount:keda:keda-operator",
              "system:serviceaccount:external-secrets:external-secrets"
            ]
          }
        }
      }
    ]
  })
}

resource "aws_iam_role_policy" "irsa_workload" {
  name = "${var.project_name}-${var.environment}-workload-irsa-policy"
  role = aws_iam_role.irsa_workload.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "SecretsManagerReadVault"
        Effect = "Allow"
        Action = [
          "secretsmanager:GetSecretValue",
          "secretsmanager:DescribeSecret"
        ]
        Resource = aws_secretsmanager_secret.togglemaster.arn
      },
      {
        Sid    = "SQSAccess"
        Effect = "Allow"
        Action = [
          "sqs:SendMessage",
          "sqs:ReceiveMessage",
          "sqs:DeleteMessage",
          "sqs:GetQueueAttributes",
          "sqs:GetQueueUrl"
        ]
        Resource = "arn:aws:sqs:${var.aws_region}:${data.aws_caller_identity.current.account_id}:*"
      },
      {
        Sid    = "DynamoDBAccess"
        Effect = "Allow"
        Action = [
          "dynamodb:PutItem",
          "dynamodb:GetItem",
          "dynamodb:UpdateItem",
          "dynamodb:Query",
          "dynamodb:Scan",
          "dynamodb:DescribeTable"
        ]
        Resource = "arn:aws:dynamodb:${var.aws_region}:${data.aws_caller_identity.current.account_id}:table/${var.dynamodb_table_name}"
      }
    ]
  })
}

# -----------------------------------------------------------------------------
# 1. Cofre Nativo AWS Secrets Manager (Criptografado em repouso via AWS KMS)
# -----------------------------------------------------------------------------
resource "aws_secretsmanager_secret" "togglemaster" {
  name                    = local.secret_name
  description             = "Cofre de segredos dos microsservicos ToggleMaster (RDS, Redis e API Keys)"
  recovery_window_in_days = 0
}

resource "aws_secretsmanager_secret_version" "togglemaster" {
  secret_id = aws_secretsmanager_secret.togglemaster.id
  secret_string = jsonencode({
    DATABASE_URL_AUTH      = "${var.rds_auth_url}?sslmode=require"
    DATABASE_URL_FLAGS     = "${var.rds_flags_url}?sslmode=require"
    DATABASE_URL_TARGETING = "${var.rds_targeting_url}?sslmode=require"
    REDIS_URL              = var.redis_url
    MASTER_KEY             = local.master_key
    SERVICE_API_KEY        = local.service_api_key
  })
}

# -----------------------------------------------------------------------------
# 1.2 Renderiza 00-namespace.yaml com a ServiceAccount anotada para IRSA
# -----------------------------------------------------------------------------
resource "local_file" "namespace" {
  filename        = "${local.rendered_dir}/00-namespace.yaml"
  file_permission = "0644"
  content         = <<-EOT
apiVersion: v1
kind: Namespace
metadata:
  name: togglemaster
  labels:
    name: togglemaster
    app.kubernetes.io/part-of: togglemaster
---
apiVersion: v1
kind: ServiceAccount
metadata:
  name: togglemaster-sa
  namespace: togglemaster
  annotations:
    eks.amazonaws.com/role-arn: ${aws_iam_role.irsa_workload.arn}
EOT
}

# -----------------------------------------------------------------------------
# 1.5 Renderiza 01-secrets.yaml (External Secrets Operator -> AWS Secrets Manager via IRSA)
# -----------------------------------------------------------------------------
resource "local_file" "secrets" {
  filename        = "${local.rendered_dir}/01-secrets.yaml"
  file_permission = "0644"
  content         = <<-EOT
apiVersion: external-secrets.io/v1
kind: SecretStore
metadata:
  name: aws-secretsmanager
  namespace: togglemaster
spec:
  provider:
    aws:
      service: SecretsManager
      region: ${var.aws_region}
      auth:
        jwt:
          serviceAccountRef:
            name: togglemaster-sa
---
apiVersion: external-secrets.io/v1
kind: ExternalSecret
metadata:
  name: togglemaster-external-secret
  namespace: togglemaster
spec:
  refreshInterval: 1m
  secretStoreRef:
    name: aws-secretsmanager
    kind: SecretStore
  target:
    name: togglemaster-secrets
    creationPolicy: Owner
  dataFrom:
    - extract:
        key: ${aws_secretsmanager_secret.togglemaster.name}
EOT
}

# -----------------------------------------------------------------------------
# 2. Renderiza 02-configmaps.yaml com as URLs do SQS, DynamoDB e Região AWS
# -----------------------------------------------------------------------------
resource "local_file" "configmaps" {
  filename        = "${local.rendered_dir}/02-configmaps.yaml"
  file_permission = "0644"
  content         = <<-EOT
apiVersion: v1
kind: ConfigMap
metadata:
  name: togglemaster-config
  namespace: togglemaster
data:
  PORT: "80"
  AUTH_SERVICE_URL: "http://auth-service.togglemaster.svc.cluster.local:80"
  FLAG_SERVICE_URL: "http://flag-service.togglemaster.svc.cluster.local:80"
  TARGETING_SERVICE_URL: "http://targeting-service.togglemaster.svc.cluster.local:80"
  AWS_REGION: "${var.aws_region}"
  AWS_DYNAMODB_TABLE: "${var.dynamodb_table_name}"
  AWS_SQS_URL: "${var.sqs_queue_url}"
EOT
}

# -----------------------------------------------------------------------------
# 2.5 Renderiza 97-keda-scaledobject.yaml com a fila SQS e região AWS reais
# -----------------------------------------------------------------------------
resource "local_file" "keda_scaledobject" {
  filename        = "${local.rendered_dir}/97-keda-scaledobject.yaml"
  file_permission = "0644"
  content         = <<-EOT
apiVersion: keda.sh/v1alpha1
kind: ScaledObject
metadata:
  name: analytics-service-keda
  namespace: togglemaster
spec:
  scaleTargetRef:
    name: analytics-service
  pollingInterval: 5
  cooldownPeriod: 30
  minReplicaCount: 1
  maxReplicaCount: 5
  advanced:
    horizontalPodAutoscalerConfig:
      behavior:
        scaleDown:
          stabilizationWindowSeconds: 30
          policies:
            - type: Percent
              value: 100
              periodSeconds: 15
            - type: Pods
              value: 4
              periodSeconds: 15
          selectPolicy: Max
  triggers:
    - type: aws-sqs-queue
      metadata:
        queueURL: ${var.sqs_queue_url}
        queueLength: "5"
        awsRegion: "${var.aws_region}"
        identityOwner: operator
EOT
}

# -----------------------------------------------------------------------------
# 3. Renderiza kustomization.yaml com os repositórios ECR reais e tag explícita
# -----------------------------------------------------------------------------
resource "local_file" "kustomization" {
  filename        = "${local.rendered_dir}/kustomization.yaml"
  file_permission = "0644"
  content         = <<-EOT
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization

namespace: togglemaster

labels:
  - pairs:
      app.kubernetes.io/part-of: togglemaster
      app.kubernetes.io/managed-by: kustomize
    includeSelectors: false

resources:
  - 00-namespace.yaml
  - 01-secrets.yaml
  - 02-configmaps.yaml
  - 03-db-init-job.yaml
  - auth-service/deployment.yaml
  - auth-service/service.yaml
  - flag-service/deployment.yaml
  - flag-service/service.yaml
  - targeting-service/deployment.yaml
  - targeting-service/service.yaml
  - evaluation-service/deployment.yaml
  - evaluation-service/service.yaml
  - analytics-service/deployment.yaml
  - analytics-service/service.yaml
  - 97-keda-scaledobject.yaml
  - 98-hpa.yaml
  - 99-ingress.yaml

images:
  - name: togglemaster/auth-service
    newName: ${lookup(var.ecr_repository_urls, "auth-service", "togglemaster/auth-service")}
    newTag: "${var.image_tag}"
  - name: togglemaster/flag-service
    newName: ${lookup(var.ecr_repository_urls, "flag-service", "togglemaster/flag-service")}
    newTag: "${var.image_tag}"
  - name: togglemaster/targeting-service
    newName: ${lookup(var.ecr_repository_urls, "targeting-service", "togglemaster/targeting-service")}
    newTag: "${var.image_tag}"
  - name: togglemaster/evaluation-service
    newName: ${lookup(var.ecr_repository_urls, "evaluation-service", "togglemaster/evaluation-service")}
    newTag: "${var.image_tag}"
  - name: togglemaster/analytics-service
    newName: ${lookup(var.ecr_repository_urls, "analytics-service", "togglemaster/analytics-service")}
    newTag: "${var.image_tag}"
EOT
}

# -----------------------------------------------------------------------------
# 4. Build & Push automático das 5 imagens Docker para o Amazon ECR
# -----------------------------------------------------------------------------
resource "terraform_data" "ecr_push" {
  count = var.build_and_push_images ? 1 : 0

  triggers_replace = [
    var.image_tag,
    "linux/amd64,linux/arm64",
    jsonencode(var.ecr_repository_urls),
    filemd5("${var.app_source_dir}/auth-service/Dockerfile"),
    filemd5("${var.app_source_dir}/flag-service/Dockerfile"),
    filemd5("${var.app_source_dir}/targeting-service/Dockerfile"),
    filemd5("${var.app_source_dir}/evaluation-service/Dockerfile"),
    filemd5("${var.app_source_dir}/analytics-service/Dockerfile")
  ]

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]
    command     = <<-EOT
      set -euo pipefail
      export PATH="/opt/homebrew/bin:$HOME/.rd/bin:/Applications/Rancher Desktop.app/Contents/Resources/resources/darwin/bin:/usr/local/bin:$PATH"

      if ! docker info >/dev/null 2>&1; then
        echo "[DOCKER] Docker daemon não está ativo. Iniciando Rancher Desktop automaticamente..."
        if [[ -d "/Applications/Rancher Desktop.app" ]]; then
          open -a "Rancher Desktop" --args --no-modal-dialogs || true
        fi
        for i in $(seq 1 45); do
          if docker info >/dev/null 2>&1; then
            echo "[DOCKER] Docker daemon pronto!"
            break
          fi
          echo "[DOCKER] Aguardando Docker daemon iniciar ($i/45)..."
          sleep 2
        done
      fi

      FIRST_REPO="${values(var.ecr_repository_urls)[0]}"
      ECR_REGISTRY="$${FIRST_REPO%%/*}"

      echo "[ECR] Autenticando Docker no registry $${ECR_REGISTRY} (${var.aws_region})..."
      aws ecr get-login-password --region "${var.aws_region}" \
        | docker login --username AWS --password-stdin "$${ECR_REGISTRY}"

      # Garante builder Buildx com suporte a multi-arch (linux/amd64,linux/arm64)
      if ! docker buildx inspect togglemaster-multiarch >/dev/null 2>&1; then
        docker buildx create --name togglemaster-multiarch --driver docker-container --use
      else
        docker buildx use togglemaster-multiarch
      fi

      SERVICES=("auth-service" "flag-service" "targeting-service" "evaluation-service" "analytics-service")
      for SVC in "$${SERVICES[@]}"; do
        REPO_URL="$${ECR_REGISTRY}/togglemaster/$${SVC}:${var.image_tag}"
        echo "[ECR] Building & pushing multi-arch $${SVC} -> $${REPO_URL} (linux/amd64,linux/arm64)..."
        docker buildx build --platform linux/amd64,linux/arm64 --push -t "$${REPO_URL}" "${var.app_source_dir}/$${SVC}"
      done
      echo "[ECR] Todas as 5 imagens multi-arch (amd64 + arm64) foram enviadas com sucesso!"
    EOT
  }
}

# -----------------------------------------------------------------------------
# 5. Deploy automático no EKS via Kustomize (kubectl apply -k) + Add-ons
# -----------------------------------------------------------------------------
resource "terraform_data" "k8s_kustomize_deploy" {
  depends_on = [
    aws_iam_role_policy.irsa_workload,
    aws_secretsmanager_secret_version.togglemaster,
    local_file.namespace,
    local_file.secrets,
    local_file.configmaps,
    local_file.keda_scaledobject,
    local_file.kustomization,
    terraform_data.ecr_push
  ]

  triggers_replace = [
    var.cluster_name,
    var.aws_region,
    aws_iam_role.irsa_workload.arn,
    aws_secretsmanager_secret_version.togglemaster.version_id,
    local_file.namespace.content_md5,
    local_file.secrets.content_md5,
    local_file.configmaps.content_md5,
    local_file.keda_scaledobject.content_md5,
    local_file.kustomization.content_md5,
    filemd5("${var.k8s_manifests_dir}/99-ingress.yaml")
  ]

  input = {
    cluster_name      = var.cluster_name
    aws_region        = var.aws_region
    irsa_role_arn     = aws_iam_role.irsa_workload.arn
    k8s_manifests_dir = var.k8s_manifests_dir
    rendered_dir      = local.rendered_dir
  }

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]
    command     = <<-EOT
      set -euo pipefail
      export PATH="/opt/homebrew/bin:$HOME/.rd/bin:/usr/local/bin:$PATH"

      echo "[EKS] Atualizando kubeconfig para o cluster ${self.input.cluster_name} (${self.input.aws_region})..."
      aws eks update-kubeconfig --name "${self.input.cluster_name}" --region "${self.input.aws_region}"

      echo "[EKS] Garantindo permissão SecretsManagerReadWrite e IMDSv2 Hop Limit = 2 nos worker nodes..."
      aws iam attach-role-policy \
        --role-name "${self.input.cluster_name}-node-role" \
        --policy-arn "arn:aws:iam::aws:policy/SecretsManagerReadWrite" 2>/dev/null || true

      NODE_IDS=$(aws ec2 describe-instances --region "${self.input.aws_region}" \
        --filters "Name=tag:eks:cluster-name,Values=${self.input.cluster_name}" "Name=instance-state-name,Values=running" \
        --query 'Reservations[].Instances[].InstanceId' --output text || true)
      for IID in $NODE_IDS; do
        aws ec2 modify-instance-metadata-options --region "${self.input.aws_region}" \
          --instance-id "$IID" --http-put-response-hop-limit 2 --http-endpoint enabled >/dev/null || true
      done

      echo "[K8S] Instalando/verificando Metrics Server (pré-requisito HPA)..."
      kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml

      echo "[K8S] Instalando/verificando External Secrets Operator (integração nativa AWS Secrets Manager via IRSA)..."
      helm repo add external-secrets https://charts.external-secrets.io --force-update
      helm upgrade --install external-secrets external-secrets/external-secrets \
        --namespace external-secrets \
        --create-namespace \
        --set installCRDs=true \
        --set serviceAccount.annotations."eks\.amazonaws\.com/role-arn"="${self.input.irsa_role_arn}" \
        --wait --timeout 180s

      echo "[K8S] Instalando/verificando KEDA v2.15.1 (Event-Driven Autoscaler para SQS via IRSA)..."
      kubectl apply --server-side -f https://github.com/kedacore/keda/releases/download/v2.15.1/keda-2.15.1.yaml
      kubectl annotate serviceaccount keda-operator -n keda \
        "eks.amazonaws.com/role-arn=${self.input.irsa_role_arn}" --overwrite || true
      kubectl rollout restart deployment/keda-operator -n keda || true

      echo "[K8S] Removendo Ingress NGINX legado (descontinuado pela comunidade Kubernetes), se existir..."
      kubectl delete namespace ingress-nginx --ignore-not-found=true --timeout=120s || true

      echo "[K8S] Instalando CRDs do Kubernetes Gateway API v1.2.1 (pré-requisito do Traefik Gateway)..."
      kubectl apply --server-side -f https://github.com/kubernetes-sigs/gateway-api/releases/download/v1.2.1/standard-install.yaml
      kubectl wait --for=condition=Established crd/gatewayclasses.gateway.networking.k8s.io crd/gateways.gateway.networking.k8s.io crd/httproutes.gateway.networking.k8s.io --timeout=60s

      echo "[K8S] Instalando/verificando Traefik Controller v3 (Kubernetes Gateway API + Ingress + AWS NLB)..."
      while kubectl get ns traefik 2>/dev/null | grep -q Terminating; do
        echo "[K8S] Aguardando namespace traefik finalizar exclusão..."
        sleep 5
      done
      helm repo add traefik https://traefik.github.io/charts --force-update
      helm upgrade --install traefik traefik/traefik \
        --namespace traefik \
        --create-namespace \
        --set providers.kubernetesCRD.enabled=true \
        --set providers.kubernetesIngress.enabled=true \
        --set providers.kubernetesIngress.publishedService.enabled=true \
        --set providers.kubernetesGateway.enabled=true \
        --set gateway.namespacePolicy=All \
        --set service.annotations."service\.beta\.kubernetes\.io/aws-load-balancer-type"="nlb" \
        --wait --timeout 180s

      echo "[K8S] Aguardando KEDA Operator e Traefik Controller ficarem disponíveis..."
      kubectl wait --namespace keda \
        --for=condition=ready pod \
        --selector=app=keda-operator \
        --timeout=180s || true
      kubectl wait --namespace traefik \
        --for=condition=ready pod \
        --selector=app.kubernetes.io/name=traefik \
        --timeout=180s || true

      echo "[K8S] Preparando diretório de manifestos renderizados fora do Git (${self.input.rendered_dir})..."
      for ITEM in 03-db-init-job.yaml 98-hpa.yaml 99-ingress.yaml auth-service flag-service targeting-service evaluation-service analytics-service; do
        cp -R "${self.input.k8s_manifests_dir}/$ITEM" "${self.input.rendered_dir}/"
      done

      echo "[K8S] Removendo Job anterior de init SQL e Secret estático legado (se existirem)..."
      kubectl delete job togglemaster-db-init -n togglemaster --ignore-not-found=true
      kubectl delete triggerauthentication keda-aws-credentials -n togglemaster --ignore-not-found=true
      if ! kubectl get externalsecret togglemaster-external-secret -n togglemaster >/dev/null 2>&1; then
        kubectl delete secret togglemaster-secrets -n togglemaster --ignore-not-found=true
      fi

      echo "[K8S] Aplicando Namespace e ExternalSecret para sincronizar cofre do AWS Secrets Manager..."
      kubectl wait --for=condition=Established crd/secretstores.external-secrets.io crd/externalsecrets.external-secrets.io --timeout=60s
      kubectl wait --for=condition=Established crd/middlewares.traefik.io crd/httproutes.gateway.networking.k8s.io --timeout=60s || true
      kubectl apply -f "${self.input.rendered_dir}/00-namespace.yaml"
      kubectl apply -f "${self.input.rendered_dir}/01-secrets.yaml"
      kubectl wait --for=condition=Ready externalsecret/togglemaster-external-secret -n togglemaster --timeout=90s

      echo "[K8S] Aplicando manifestos completos via Kustomize (kubectl apply -k ${self.input.rendered_dir})..."
      kubectl apply -k "${self.input.rendered_dir}"

      echo "[K8S] Aguardando conclusão do Job de inicialização dos 3 bancos RDS..."
      kubectl wait --for=condition=complete job/togglemaster-db-init -n togglemaster --timeout=120s

      echo "[K8S] Reiniciando e aguardando rollout dos 5 microsserviços..."
      kubectl rollout restart deployment/auth-service deployment/flag-service deployment/targeting-service deployment/evaluation-service deployment/analytics-service -n togglemaster
      for DEP in auth-service flag-service targeting-service evaluation-service analytics-service; do
        kubectl rollout status deployment/"$DEP" -n togglemaster --timeout=120s
      done

      echo "[K8S] Deploy Kustomize + Traefik Gateway API + AWS Secrets Manager concluído com 100% de sucesso!"
    EOT
  }

  # No destroy, remove o Gateway/Ingress e LoadBalancer da AWS antes de destruir a VPC/EKS
  provisioner "local-exec" {
    when        = destroy
    interpreter = ["/bin/bash", "-c"]
    command     = <<-EOT
      export PATH="/opt/homebrew/bin:$HOME/.rd/bin:/usr/local/bin:$PATH"
      if aws eks update-kubeconfig --name "${self.input.cluster_name}" --region "${self.input.aws_region}" 2>/dev/null; then
        echo "[K8S] Removendo recursos Kustomize e Load Balancer antes de destruir a infraestrutura..."
        kubectl delete -k "${self.input.k8s_manifests_dir}" --ignore-not-found=true --timeout=60s || true
        kubectl delete namespace traefik --ignore-not-found=true --timeout=120s || true
        kubectl delete namespace ingress-nginx --ignore-not-found=true --timeout=120s || true
      fi
    EOT
  }
}
