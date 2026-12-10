locals {
  repo_parts       = split("/", var.github_repository)
  github_owner     = length(local.repo_parts) == 2 ? local.repo_parts[0] : ""
  github_repo      = length(local.repo_parts) == 2 ? local.repo_parts[1] : ""
  enabled          = var.enable_github_sync && local.github_owner != "" && local.github_repo != "" && var.github_token != ""
  use_key_fallback = local.enabled && var.aws_role_to_assume == ""
}

resource "github_actions_secret" "aws_role_to_assume" {
  count       = local.enabled && var.aws_role_to_assume != "" ? 1 : 0
  repository  = local.github_repo
  secret_name = "AWS_ROLE_TO_ASSUME"
  value       = var.aws_role_to_assume
}

resource "github_actions_secret" "aws_access_key_id" {
  count       = local.use_key_fallback && var.aws_access_key_id != "" ? 1 : 0
  repository  = local.github_repo
  secret_name = "AWS_ACCESS_KEY_ID"
  value       = var.aws_access_key_id
}

resource "github_actions_secret" "aws_secret_access_key" {
  count       = local.use_key_fallback && var.aws_secret_access_key != "" ? 1 : 0
  repository  = local.github_repo
  secret_name = "AWS_SECRET_ACCESS_KEY"
  value       = var.aws_secret_access_key
}

resource "github_actions_secret" "aws_session_token" {
  count       = local.use_key_fallback && var.aws_session_token != "" ? 1 : 0
  repository  = local.github_repo
  secret_name = "AWS_SESSION_TOKEN"
  value       = var.aws_session_token
}

resource "github_actions_secret" "defectdojo_url" {
  count       = local.enabled && var.defectdojo_url != "" ? 1 : 0
  repository  = local.github_repo
  secret_name = "DEFECTDOJO_URL"
  value       = var.defectdojo_url
}

resource "github_actions_secret" "defectdojo_api_key" {
  count       = local.enabled && var.defectdojo_api_key != "" ? 1 : 0
  repository  = local.github_repo
  secret_name = "DEFECTDOJO_API_KEY"
  value       = var.defectdojo_api_key
}

resource "github_actions_variable" "aws_region" {
  count         = local.enabled && var.aws_region != "" ? 1 : 0
  repository    = local.github_repo
  variable_name = "AWS_REGION"
  value         = var.aws_region
}

resource "github_actions_variable" "eks_base_url" {
  count         = local.enabled && var.eks_base_url != "" ? 1 : 0
  repository    = local.github_repo
  variable_name = "EKS_BASE_URL"
  value         = var.eks_base_url
}
