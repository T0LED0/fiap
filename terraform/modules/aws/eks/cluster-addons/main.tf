data "aws_caller_identity" "current" {}

resource "random_password" "master_key" {
  length  = 32
  special = false
}

resource "random_password" "service_api_key" {
  length  = 32
  special = false
}

locals {
  use_lab_role    = var.lab_role_arn != ""
  secret_name     = "${var.project_name}-${var.environment}-togglemaster-secrets"
  master_key      = var.master_key != "" ? var.master_key : "tm_master_${random_password.master_key.result}"
  service_api_key = var.service_api_key != "" ? var.service_api_key : "tm_svc_${random_password.service_api_key.result}"
  oidc_issuer     = replace(var.cluster_oidc_issuer_url, "https://", "")
  irsa_role_arn   = local.use_lab_role ? var.lab_role_arn : aws_iam_role.irsa_workload[0].arn
}

# -----------------------------------------------------------------------------
# 1. AWS Secrets Manager (Cofre criptografado via KMS — zero segredos no Git)
# -----------------------------------------------------------------------------
resource "aws_secretsmanager_secret" "togglemaster" {
  name                    = local.secret_name
  description             = "Cofre de segredos dos microsservicos ToggleMaster (RDS, Redis e API Keys)"
  recovery_window_in_days = 0

  tags = {
    Name        = local.secret_name
    Environment = var.environment
    Project     = var.project_name
  }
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
# 2. EKS OIDC Provider & IRSA Role (Conta Padrão — ignorado no AWS Academy)
# -----------------------------------------------------------------------------
data "tls_certificate" "eks" {
  count = local.use_lab_role ? 0 : 1
  url   = var.cluster_oidc_issuer_url
}

resource "aws_iam_openid_connect_provider" "eks" {
  count           = local.use_lab_role ? 0 : 1
  url             = var.cluster_oidc_issuer_url
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = [data.tls_certificate.eks[0].certificates[0].sha1_fingerprint]

  tags = {
    Name        = "${var.project_name}-${var.environment}-eks-oidc"
    Environment = var.environment
    Project     = var.project_name
  }
}

resource "aws_iam_role" "irsa_workload" {
  count = local.use_lab_role ? 0 : 1
  name  = "${var.project_name}-${var.environment}-workload-irsa-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = aws_iam_openid_connect_provider.eks[0].arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "${local.oidc_issuer}:aud" = "sts.amazonaws.com"
          }
          StringLike = {
            "${local.oidc_issuer}:sub" = [
              "system:serviceaccount:${var.app_namespace}:togglemaster-sa",
              "system:serviceaccount:keda:keda-operator",
              "system:serviceaccount:external-secrets:external-secrets"
            ]
          }
        }
      }
    ]
  })

  tags = {
    Name        = "${var.project_name}-${var.environment}-workload-irsa-role"
    Environment = var.environment
    Project     = var.project_name
  }
}

resource "aws_iam_role_policy" "irsa_workload" {
  count = local.use_lab_role ? 0 : 1
  name  = "${var.project_name}-${var.environment}-workload-irsa-policy"
  role  = aws_iam_role.irsa_workload[0].id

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
        Resource = var.sqs_queue_arn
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
# 3. Bootstrap Kubernetes Namespace, ServiceAccount (IRSA) e ConfigMap
# -----------------------------------------------------------------------------
resource "kubernetes_namespace_v1" "togglemaster" {
  metadata {
    name = var.app_namespace
    labels = {
      name                        = var.app_namespace
      "app.kubernetes.io/part-of" = "togglemaster"
    }
  }

  lifecycle {
    ignore_changes = [
      metadata[0].labels,
      metadata[0].annotations
    ]
  }
}

resource "kubernetes_service_account_v1" "togglemaster" {
  metadata {
    name      = "togglemaster-sa"
    namespace = kubernetes_namespace_v1.togglemaster.metadata[0].name
    annotations = local.use_lab_role ? {} : {
      "eks.amazonaws.com/role-arn" = aws_iam_role.irsa_workload[0].arn
    }
  }
}

resource "kubernetes_config_map_v1" "togglemaster" {
  metadata {
    name      = "togglemaster-config"
    namespace = kubernetes_namespace_v1.togglemaster.metadata[0].name
  }

  data = {
    PORT                        = "80"
    AUTH_SERVICE_URL            = "http://auth-service.${var.app_namespace}.svc.cluster.local:80"
    FLAG_SERVICE_URL            = "http://flag-service.${var.app_namespace}.svc.cluster.local:80"
    TARGETING_SERVICE_URL       = "http://targeting-service.${var.app_namespace}.svc.cluster.local:80"
    AWS_REGION                  = var.aws_region
    AWS_DYNAMODB_TABLE          = var.dynamodb_table_name
    AWS_SQS_URL                 = var.sqs_queue_url
    SECRETS_MANAGER_SECRET_NAME = aws_secretsmanager_secret.togglemaster.name
  }
}

# -----------------------------------------------------------------------------
# 4. EKS Platform Add-ons via Helm (Declarativo — sem kubectl apply manual)
# -----------------------------------------------------------------------------
resource "helm_release" "metrics_server" {
  name       = "metrics-server"
  repository = "https://kubernetes-sigs.github.io/metrics-server/"
  chart      = "metrics-server"
  version    = var.metrics_server_chart_version
  namespace  = "kube-system"
  timeout    = 300
  wait       = true
}

resource "helm_release" "external_secrets" {
  name             = "external-secrets"
  repository       = "https://charts.external-secrets.io"
  chart            = "external-secrets"
  version          = var.eso_chart_version
  namespace        = "external-secrets"
  create_namespace = true
  timeout          = 300
  wait             = true

  values = [
    yamlencode({
      installCRDs = true
      serviceAccount = {
        annotations = local.use_lab_role ? {} : {
          "eks.amazonaws.com/role-arn" = aws_iam_role.irsa_workload[0].arn
        }
      }
    })
  ]

  depends_on = [aws_iam_role_policy.irsa_workload]
}

resource "helm_release" "keda" {
  name             = "keda"
  repository       = "https://kedacore.github.io/charts"
  chart            = "keda"
  version          = var.keda_chart_version
  namespace        = "keda"
  create_namespace = true
  timeout          = 300
  wait             = true

  values = [
    yamlencode({
      serviceAccount = {
        operator = {
          annotations = local.use_lab_role ? {} : {
            "eks.amazonaws.com/role-arn" = aws_iam_role.irsa_workload[0].arn
          }
        }
      }
    })
  ]

  depends_on = [aws_iam_role_policy.irsa_workload]
}

resource "helm_release" "traefik" {
  name             = "traefik"
  repository       = "https://traefik.github.io/charts"
  chart            = "traefik"
  version          = var.traefik_chart_version
  namespace        = "traefik"
  create_namespace = true
  timeout          = 300
  wait             = true

  values = [
    yamlencode({
      providers = {
        kubernetesCRD = {
          enabled             = true
          allowCrossNamespace = true
        }
        kubernetesIngress = {
          enabled = true
          publishedService = {
            enabled = true
          }
        }
        kubernetesGateway = {
          enabled = true
        }
      }
      gateway = {
        namespacePolicy = "All"
      }
      service = {
        annotations = {
          "service.beta.kubernetes.io/aws-load-balancer-type"   = "nlb"
          "service.beta.kubernetes.io/aws-load-balancer-scheme" = "internet-facing"
        }
      }
      extraObjects = [
        {
          apiVersion = "traefik.io/v1alpha1"
          kind       = "Middleware"
          metadata = {
            name      = "defectdojo-stripprefix"
            namespace = "traefik"
          }
          spec = {
            stripPrefix = {
              prefixes = ["/defectdojo"]
            }
          }
        }
      ]
    })
  ]
}

# -----------------------------------------------------------------------------
# 5. ArgoCD (Motor GitOps da Fase 3 — exposto via Traefik em /argocd)
# -----------------------------------------------------------------------------
resource "helm_release" "argocd" {
  name             = "argocd"
  repository       = "https://argoproj.github.io/argo-helm"
  chart            = "argo-cd"
  version          = var.argocd_chart_version
  namespace        = var.argocd_namespace
  create_namespace = true
  timeout          = 600
  wait             = true

  values = [
    yamlencode({
      configs = {
        params = {
          "server.insecure" = true
          "server.rootpath" = "/argocd"
          "server.basehref" = "/argocd/"
        }
      }
      dex = {
        enabled = false
      }
      notifications = {
        enabled = false
      }
      server = {
        service = {
          type = var.argocd_service_type
          annotations = var.argocd_service_type == "LoadBalancer" ? {
            "service.beta.kubernetes.io/aws-load-balancer-type"   = "nlb"
            "service.beta.kubernetes.io/aws-load-balancer-scheme" = "internet-facing"
          } : {}
        }
      }
    })
  ]
}

resource "kubernetes_ingress_v1" "argocd" {
  metadata {
    name      = "argocd-traefik-ingress"
    namespace = var.argocd_namespace
    annotations = {
      "traefik.ingress.kubernetes.io/router.entrypoints" = "web"
    }
  }

  spec {
    ingress_class_name = "traefik"

    rule {
      http {
        path {
          path      = "/argocd"
          path_type = "Prefix"

          backend {
            service {
              name = "argocd-server"
              port {
                number = 80
              }
            }
          }
        }
      }
    }
  }

  depends_on = [
    helm_release.traefik,
    helm_release.argocd
  ]
}

# -----------------------------------------------------------------------------
# 6. OWASP DefectDojo (Gestão de Vulnerabilidades — exposto via Traefik em /defectdojo)
# -----------------------------------------------------------------------------
resource "helm_release" "defectdojo" {
  count            = var.enable_defectdojo ? 1 : 0
  name             = "defectdojo"
  repository       = "https://raw.githubusercontent.com/DefectDojo/django-DefectDojo/helm-charts"
  chart            = "defectdojo"
  version          = var.defectdojo_chart_version
  namespace        = var.defectdojo_namespace
  create_namespace = true
  timeout          = 900
  wait             = true
  cleanup_on_fail  = true

  values = [
    yamlencode({
      createSecret           = true
      createPostgresqlSecret = true
      createValkeySecret     = true
      host                   = var.defectdojo_host
      postgresql = {
        enabled = true
        primary = {
          persistence = {
            enabled = var.defectdojo_persistence_enabled
          }
        }
      }
      valkey = {
        enabled = true
        persistence = {
          enabled = var.defectdojo_persistence_enabled
        }
      }
      localsettingspy = var.defectdojo_service_type == "ClusterIP" ? "FORCE_SCRIPT_NAME = \"/defectdojo\"\nUSE_X_FORWARDED_HOST = True\nLOGIN_EXEMPT_URLS = (*LOGIN_EXEMPT_URLS, r\"^login$\", r\"^logout$\")\n" : ""
      extraConfigs = merge(
        {
          DD_ALLOWED_HOSTS          = "*"
          DD_SESSION_COOKIE_SECURE  = "False"
          DD_CSRF_COOKIE_SECURE     = "False"
          DD_UWSGI_NUM_OF_PROCESSES = "2"
          DD_UWSGI_NUM_OF_THREADS   = "2"
        },
        var.defectdojo_service_type == "ClusterIP" ? {
          DD_STATIC_URL         = "/defectdojo/static/"
          DD_LOGIN_URL          = "/defectdojo/login"
          DD_LOGIN_REDIRECT_URL = "/defectdojo/"
        } : {}
      )
      django = {
        ingress = {
          enabled     = false
          activateTLS = false
        }
        service = {
          type = var.defectdojo_service_type
          annotations = var.defectdojo_service_type == "LoadBalancer" ? {
            "service.beta.kubernetes.io/aws-load-balancer-type"   = "nlb"
            "service.beta.kubernetes.io/aws-load-balancer-scheme" = "internet-facing"
          } : {}
        }
      }
    })
  ]
}

resource "kubernetes_ingress_v1" "defectdojo" {
  count = var.enable_defectdojo ? 1 : 0

  metadata {
    name      = "defectdojo-traefik-ingress"
    namespace = var.defectdojo_namespace
    annotations = {
      "traefik.ingress.kubernetes.io/router.entrypoints" = "web"
      "traefik.ingress.kubernetes.io/router.middlewares" = "traefik-defectdojo-stripprefix@kubernetescrd"
    }
  }

  spec {
    ingress_class_name = "traefik"

    rule {
      http {
        path {
          path      = "/defectdojo"
          path_type = "Prefix"

          backend {
            service {
              name = "defectdojo-django"
              port {
                number = 80
              }
            }
          }
        }
      }
    }
  }

  depends_on = [
    helm_release.traefik,
    helm_release.defectdojo
  ]
}

data "kubernetes_service_v1" "traefik" {
  metadata {
    name      = "traefik"
    namespace = "traefik"
  }

  depends_on = [helm_release.traefik]
}

data "kubernetes_service_v1" "defectdojo" {
  count = var.enable_defectdojo ? 1 : 0

  metadata {
    name      = "defectdojo-django"
    namespace = var.defectdojo_namespace
  }

  depends_on = [helm_release.defectdojo]
}

data "kubernetes_secret_v1" "defectdojo" {
  count = var.enable_defectdojo ? 1 : 0

  metadata {
    name      = "defectdojo"
    namespace = var.defectdojo_namespace
  }

  depends_on = [helm_release.defectdojo]
}

locals {
  traefik_lb_hostname = try(
    data.kubernetes_service_v1.traefik.status[0].load_balancer[0].ingress[0].hostname,
    ""
  )
  traefik_base_url = local.traefik_lb_hostname != "" ? "http://${local.traefik_lb_hostname}" : ""
  argocd_url       = local.traefik_base_url != "" ? "${local.traefik_base_url}/argocd" : ""

  defectdojo_lb_hostname = var.enable_defectdojo ? try(
    data.kubernetes_service_v1.defectdojo[0].status[0].load_balancer[0].ingress[0].hostname,
    ""
  ) : ""
  defectdojo_url = var.enable_defectdojo ? (
    var.defectdojo_service_type == "LoadBalancer"
    ? (local.defectdojo_lb_hostname != "" ? "http://${local.defectdojo_lb_hostname}" : "")
    : (local.traefik_base_url != "" ? "${local.traefik_base_url}/defectdojo" : "")
  ) : ""

  defectdojo_admin_password = var.enable_defectdojo ? try(
    data.kubernetes_secret_v1.defectdojo[0].data["DD_ADMIN_PASSWORD"],
    ""
  ) : ""
}

data "external" "defectdojo_token" {
  count   = var.enable_defectdojo ? 1 : 0
  program = ["python3", "${path.module}/scripts/fetch-defectdojo-token.py"]

  query = {
    url      = local.defectdojo_url
    username = "admin"
    password = local.defectdojo_admin_password
  }

  depends_on = [
    helm_release.traefik,
    helm_release.defectdojo,
    kubernetes_ingress_v1.defectdojo,
    data.kubernetes_service_v1.traefik,
    data.kubernetes_service_v1.defectdojo,
    data.kubernetes_secret_v1.defectdojo
  ]
}
