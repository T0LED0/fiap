include "root" {
  path   = find_in_parent_folders("root.hcl")
  expose = true
}

terraform {
  source = "${dirname(find_in_parent_folders("root.hcl"))}/../../../modules/aws/eks/argocd-apps"
}

dependency "eks" {
  config_path = "../eks"

  mock_outputs = {
    cluster_name                       = include.root.locals.cluster_name
    cluster_endpoint                   = "https://mock.gr7.us-east-2.eks.amazonaws.com"
    cluster_certificate_authority_data = "bW9jaw=="
  }
}

dependency "ecr" {
  config_path = "../ecr"

  mock_outputs = {
    repository_urls = {
      "auth-service"       = "000000000000.dkr.ecr.us-east-2.amazonaws.com/togglemaster/auth-service"
      "flag-service"       = "000000000000.dkr.ecr.us-east-2.amazonaws.com/togglemaster/flag-service"
      "targeting-service"  = "000000000000.dkr.ecr.us-east-2.amazonaws.com/togglemaster/targeting-service"
      "evaluation-service" = "000000000000.dkr.ecr.us-east-2.amazonaws.com/togglemaster/evaluation-service"
      "analytics-service"  = "000000000000.dkr.ecr.us-east-2.amazonaws.com/togglemaster/analytics-service"
    }
  }
}

dependency "cluster_addons" {
  config_path = "../cluster-addons"

  mock_outputs = {
    app_namespace    = "togglemaster"
    argocd_namespace = "argocd"
  }
}

dependency "github_actions_config" {
  config_path = "../github-actions-config"

  mock_outputs = {
    configured_secrets = [
      "AWS_ROLE_TO_ASSUME",
      "DEFECTDOJO_URL",
      "DEFECTDOJO_API_KEY"
    ]
  }
}

inputs = {
  aws_region                         = get_env("AWS_DEFAULT_REGION", "us-east-2")
  cluster_name                       = dependency.eks.outputs.cluster_name
  cluster_endpoint                   = dependency.eks.outputs.cluster_endpoint
  cluster_certificate_authority_data = dependency.eks.outputs.cluster_certificate_authority_data

  app_namespace    = dependency.cluster_addons.outputs.app_namespace
  argocd_namespace = dependency.cluster_addons.outputs.argocd_namespace

  gitops_repo_url        = get_env("GITOPS_REPO_URL", "https://github.com/T0LED0/fiap.git")
  gitops_target_revision = get_env("GITOPS_TARGET_REVISION", "master")
  gitops_apps_path       = get_env("GITOPS_APPS_PATH", "gitops/argocd/apps")

  ecr_repository_prefix     = "togglemaster"
  ecr_repository_urls       = dependency.ecr.outputs.repository_urls
  github_repository         = get_env("GITHUB_REPOSITORY", "T0LED0/fiap")
  github_token              = get_env("GITHUB_TOKEN", "")
  configured_github_secrets = dependency.github_actions_config.outputs.configured_secrets
  auto_trigger_ci           = get_env("AUTO_TRIGGER_CI", "false") == "true"
  ci_wait_timeout_seconds   = tonumber(get_env("CI_WAIT_TIMEOUT_SECONDS", "900"))
}
