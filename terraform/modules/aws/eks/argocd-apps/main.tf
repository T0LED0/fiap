locals {
  services = length(var.ecr_repository_urls) > 0 ? sort(keys(var.ecr_repository_urls)) : [
    "analytics-service",
    "auth-service",
    "evaluation-service",
    "flag-service",
    "targeting-service"
  ]
}

# -----------------------------------------------------------------------------
# 1. Day-0 Gate: Garante que as 5 imagens existem no ECR e no GitOps antes do ArgoCD
#    (Depende via Terragrunt de ecr + cluster-addons [DefectDojo] + github-actions-config)
# -----------------------------------------------------------------------------
resource "terraform_data" "bootstrap_ecr_images" {
  count = var.gitops_repo_url != "" ? 1 : 0

  triggers_replace = {
    ecr_repos      = join(",", sort(values(var.ecr_repository_urls)))
    github_repo    = var.github_repository
    target_branch  = var.gitops_target_revision
    auto_trigger   = tostring(var.auto_trigger_ci)
    github_secrets = join(",", sort(var.configured_github_secrets))
  }

  provisioner "local-exec" {
    command = "python3 ${path.module}/scripts/bootstrap-ecr-images.py"
    environment = {
      AWS_REGION            = var.aws_region
      ECR_REPOSITORY_PREFIX = var.ecr_repository_prefix
      SERVICES              = join(",", local.services)
      GITHUB_REPOSITORY     = var.github_repository
      GITHUB_BRANCH         = var.gitops_target_revision
      GITHUB_TOKEN          = var.github_token
      AUTO_TRIGGER_CI       = tostring(var.auto_trigger_ci)
      WAIT_TIMEOUT_SECONDS  = tostring(var.ci_wait_timeout_seconds)
    }
  }
}

# -----------------------------------------------------------------------------
# 2. ArgoCD App-of-Apps (togglemaster-root -> gitops/argocd/apps)
#    Só é criado após as imagens existirem no ECR e o CI atualizar gitops/*/deployment.yaml
# -----------------------------------------------------------------------------
resource "helm_release" "argocd_apps" {
  count      = var.gitops_repo_url != "" ? 1 : 0
  name       = "argocd-apps"
  repository = "https://argoproj.github.io/argo-helm"
  chart      = "argocd-apps"
  version    = var.argocd_apps_chart_version
  namespace  = var.argocd_namespace
  timeout    = 300
  wait       = true

  values = [
    yamlencode({
      projects = {
        togglemaster = {
          namespace   = var.argocd_namespace
          description = "ToggleMaster Phase 3 GitOps Project"
          sourceRepos = [var.gitops_repo_url]
          destinations = [
            {
              namespace = var.app_namespace
              server    = "https://kubernetes.default.svc"
            },
            {
              namespace = var.argocd_namespace
              server    = "https://kubernetes.default.svc"
            }
          ]
          clusterResourceWhitelist = [
            {
              group = "*"
              kind  = "*"
            }
          ]
        }
      }
      applications = {
        "togglemaster-root" = {
          namespace = var.argocd_namespace
          project   = "togglemaster"
          source = {
            repoURL        = var.gitops_repo_url
            targetRevision = var.gitops_target_revision
            path           = var.gitops_apps_path
          }
          destination = {
            server    = "https://kubernetes.default.svc"
            namespace = var.argocd_namespace
          }
          syncPolicy = {
            automated = {
              prune    = true
              selfHeal = true
            }
            syncOptions = [
              "CreateNamespace=true"
            ]
          }
        }
      }
    })
  ]

  depends_on = [terraform_data.bootstrap_ecr_images]
}
