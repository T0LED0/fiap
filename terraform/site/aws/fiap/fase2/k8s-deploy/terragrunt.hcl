include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "${dirname(find_in_parent_folders("root.hcl"))}/../../../modules/aws/k8s-deploy"
}

dependency "eks" {
  config_path = "../eks"

  mock_outputs = {
    cluster_name            = "togglemaster-cluster"
    cluster_endpoint        = "https://mock.gr7.us-east-2.eks.amazonaws.com"
    cluster_oidc_issuer_url = "https://oidc.eks.us-east-2.amazonaws.com/id/00000000000000000000000000000000"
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
  }
}

dependency "dynamodb" {
  config_path = "../dynamodb"

  mock_outputs = {
    table_name = "ToggleMasterAnalytics"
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

inputs = {
  aws_region              = get_env("AWS_DEFAULT_REGION", "us-east-2")
  master_key              = get_env("MASTER_KEY", "")
  service_api_key         = get_env("SERVICE_API_KEY", "")
  cluster_name            = dependency.eks.outputs.cluster_name
  cluster_oidc_issuer_url = dependency.eks.outputs.cluster_oidc_issuer_url
  rds_auth_url            = dependency.rds.outputs.rds_auth_url
  rds_flags_url       = dependency.rds.outputs.rds_flags_url
  rds_targeting_url   = dependency.rds.outputs.rds_targeting_url
  redis_url           = dependency.elasticache.outputs.redis_url
  sqs_queue_url       = dependency.sqs.outputs.queue_url
  dynamodb_table_name = dependency.dynamodb.outputs.table_name
  ecr_repository_urls = dependency.ecr.outputs.repository_urls

  image_tag             = "1.0.0"
  k8s_manifests_dir     = "${get_terragrunt_dir()}/../../../../../../fase-2/k8s"
  app_source_dir        = "${get_terragrunt_dir()}/../../../../../../fase-2/app"
  build_and_push_images = true
}
