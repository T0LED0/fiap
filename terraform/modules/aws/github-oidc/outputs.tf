output "github_oidc_provider_arn" {
  description = "ARN of the GitHub Actions OIDC identity provider"
  value       = local.oidc_provider_arn
}

output "github_actions_role_arn" {
  description = "IAM Role ARN to configure in GitHub Actions (AWS_ROLE_TO_ASSUME)"
  value       = local.enabled ? aws_iam_role.github_actions_ecr[0].arn : ""
}

output "github_actions_role_name" {
  description = "IAM Role name assumed by GitHub Actions workflows"
  value       = local.enabled ? aws_iam_role.github_actions_ecr[0].name : ""
}
