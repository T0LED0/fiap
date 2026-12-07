output "secrets_manager_name" {
  description = "Name of the AWS Secrets Manager vault storing ToggleMaster secrets"
  value       = aws_secretsmanager_secret.togglemaster.name
}

output "secrets_manager_arn" {
  description = "ARN of the AWS Secrets Manager vault storing ToggleMaster secrets"
  value       = aws_secretsmanager_secret.togglemaster.arn
}

output "irsa_role_arn" {
  description = "IAM Role ARN used by ToggleMaster pods, ESO, and KEDA (IRSA or LabRole fallback)"
  value       = local.irsa_role_arn
}

output "argocd_namespace" {
  description = "Namespace where ArgoCD is installed"
  value       = helm_release.argocd.namespace
}

output "argocd_admin_password_command" {
  description = "Command to retrieve the initial ArgoCD admin password"
  value       = "kubectl -n ${var.argocd_namespace} get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d && echo"
}

output "argocd_port_forward_command" {
  description = "Command to access the ArgoCD Web UI locally via port-forward"
  value       = "kubectl port-forward svc/argocd-server -n ${var.argocd_namespace} 8080:80"
}
