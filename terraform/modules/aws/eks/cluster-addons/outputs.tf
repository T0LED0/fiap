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

output "app_namespace" {
  description = "Namespace where ToggleMaster workloads run"
  value       = kubernetes_namespace_v1.togglemaster.metadata[0].name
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

output "defectdojo_namespace" {
  description = "Namespace where OWASP DefectDojo is installed"
  value       = var.enable_defectdojo ? var.defectdojo_namespace : ""
}

output "defectdojo_admin_password_command" {
  description = "Command to retrieve the initial DefectDojo admin password"
  value       = "kubectl -n ${var.defectdojo_namespace} get secret defectdojo -o jsonpath='{.data.DD_ADMIN_PASSWORD}' | base64 -d && echo"
}

output "argocd_url" {
  description = "Public HTTP URL of the ArgoCD Web UI routed via Traefik (/argocd)"
  value       = local.argocd_url
}

output "defectdojo_url_command" {
  description = "Command to retrieve the DefectDojo URL via Traefik NLB"
  value       = "echo \"http://$(kubectl get svc traefik -n traefik -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')/defectdojo\""
}

output "traefik_base_url" {
  description = "Public HTTP base URL of the single Traefik AWS NLB for apps, ArgoCD, DefectDojo and live DAST"
  value       = local.traefik_base_url
}

output "defectdojo_url" {
  description = "Public HTTP URL of OWASP DefectDojo (routed via Traefik /defectdojo)"
  value       = local.defectdojo_url
}

output "defectdojo_api_key" {
  description = "OWASP DefectDojo API v2 token automatically retrieved for CI ingestion"
  value       = var.enable_defectdojo ? try(data.external.defectdojo_token[0].result.token, "") : ""
  sensitive   = true
}
