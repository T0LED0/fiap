output "argocd_root_app" {
  description = "Name of the ArgoCD App-of-Apps root application"
  value       = var.gitops_repo_url != "" ? "togglemaster-root" : ""
}

output "argocd_namespace" {
  description = "Namespace where ArgoCD applications are reconciled"
  value       = var.argocd_namespace
}

output "synced_services" {
  description = "Microservices validated in ECR before ArgoCD App-of-Apps sync"
  value       = local.services
}
