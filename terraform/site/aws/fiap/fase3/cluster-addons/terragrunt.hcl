include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "${dirname(find_in_parent_folders("root.hcl"))}/../../../modules/aws/eks/cluster-addons"
}

dependency "eks" {
  config_path = "../eks"

  mock_outputs = {
    cluster_name                       = "togglemaster-cluster"
    cluster_endpoint                   = "https://mock.gr7.us-east-2.eks.amazonaws.com"
    cluster_certificate_authority_data = "bW9jaw=="
    cluster_oidc_issuer_url            = "https://oidc.eks.us-east-2.amazonaws.com/id/00000000000000000000000000000000"
  }
}

dependency "rds" {
  config_path = "../rds"

  mock_outputs = {
    rds_auth_url      = "postgres://postgres:placeholder@mock-auth-db:5432/auth_db"
    rds_flags_url     = "postgres://postgres:placeholder@mock-flags-db:5432/flags_db"
    rds_targeting_url = "postgres://postgres:placeholder@mock-targeting-db:5432/targeting_db"
  }
}

dependency "elasticache" {
  config_path = "../elasticache"

  mock_outputs = {
    redis_url = "redis://mock-redis:6379"
  }
}

dependency "sqs" {
  config_path = "../sqs"

  mock_outputs = {
    queue_url = "https://sqs.us-east-2.amazonaws.com/000000000000/togglemaster-events"
    queue_arn = "arn:aws:sqs:us-east-2:000000000000:togglemaster-events"
  }
}

dependency "dynamodb" {
  config_path = "../dynamodb"

  mock_outputs = {
    table_name = "ToggleMasterAnalytics"
  }
}

inputs = {
  aws_region                         = get_env("AWS_DEFAULT_REGION", "us-east-2")
  cluster_name                       = dependency.eks.outputs.cluster_name
  cluster_endpoint                   = dependency.eks.outputs.cluster_endpoint
  cluster_certificate_authority_data = dependency.eks.outputs.cluster_certificate_authority_data
  cluster_oidc_issuer_url            = dependency.eks.outputs.cluster_oidc_issuer_url
  lab_role_arn                       = get_env("AWS_LAB_ROLE_ARN", "")

  rds_auth_url        = dependency.rds.outputs.rds_auth_url
  rds_flags_url       = dependency.rds.outputs.rds_flags_url
  rds_targeting_url   = dependency.rds.outputs.rds_targeting_url
  redis_url           = dependency.elasticache.outputs.redis_url
  sqs_queue_url       = dependency.sqs.outputs.queue_url
  sqs_queue_arn       = dependency.sqs.outputs.queue_arn
  dynamodb_table_name = dependency.dynamodb.outputs.table_name

  master_key      = get_env("MASTER_KEY", "")
  service_api_key = get_env("SERVICE_API_KEY", "")

  argocd_service_type    = get_env("ARGOCD_SERVICE_TYPE", "ClusterIP")
  gitops_repo_url        = get_env("GITOPS_REPO_URL", "https://github.com/T0LED0/fiap.git")
  gitops_target_revision = get_env("GITOPS_TARGET_REVISION", "master")
  gitops_apps_path       = get_env("GITOPS_APPS_PATH", "gitops/argocd/apps")

  enable_defectdojo              = get_env("ENABLE_DEFECTDOJO", "true") == "true"
  defectdojo_service_type        = get_env("DEFECTDOJO_SERVICE_TYPE", "LoadBalancer")
  defectdojo_persistence_enabled = get_env("DEFECTDOJO_PERSISTENCE_ENABLED", "false") == "true"
}
