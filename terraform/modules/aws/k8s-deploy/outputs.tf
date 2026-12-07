output "kustomization_path" {
  description = "Path to the rendered Kustomization directory"
  value       = var.k8s_manifests_dir
}

output "secrets_manager_arn" {
  description = "ARN of the AWS Secrets Manager vault storing ToggleMaster secrets"
  value       = aws_secretsmanager_secret.togglemaster.arn
}

output "irsa_role_arn" {
  description = "ARN of the IAM Role for Service Accounts (IRSA) via OIDC"
  value       = aws_iam_role.irsa_workload.arn
}

output "deploy_status" {
  description = "Status of the Kustomize deployment on EKS"
  value       = "Deployed to cluster ${var.cluster_name} via Kustomize + AWS Secrets Manager (${aws_secretsmanager_secret.togglemaster.name})"
  depends_on  = [terraform_data.k8s_kustomize_deploy]
}
