output "github_repository" {
  description = "GitHub repository updated with Actions secrets and variables"
  value       = var.github_repository
}

output "configured_secrets" {
  description = "Names of GitHub Actions secrets automatically synced by Terraform"
  value = compact([
    length(github_actions_secret.aws_role_to_assume) > 0 ? "AWS_ROLE_TO_ASSUME" : "",
    length(github_actions_secret.defectdojo_url) > 0 ? "DEFECTDOJO_URL" : "",
    length(github_actions_secret.defectdojo_api_key) > 0 ? "DEFECTDOJO_API_KEY" : ""
  ])
}

output "configured_variables" {
  description = "Names of GitHub Actions variables automatically synced by Terraform"
  value = compact([
    length(github_actions_variable.aws_region) > 0 ? "AWS_REGION" : "",
    length(github_actions_variable.eks_base_url) > 0 ? "EKS_BASE_URL" : ""
  ])
}
