variable "project_name" {
  type        = string
  description = "Project name"
  default     = "togglemaster"
}

variable "environment" {
  type        = string
  description = "Deployment environment"
  default     = "fase3"
}

variable "aws_region" {
  type        = string
  description = "AWS region where EKS and ECR repositories run"
  default     = "us-east-2"
}

variable "cluster_name" {
  type        = string
  description = "EKS cluster name"
}

variable "cluster_endpoint" {
  type        = string
  description = "EKS cluster API server endpoint"
}

variable "cluster_certificate_authority_data" {
  type        = string
  description = "Base64-encoded certificate authority data for the EKS cluster"
}

variable "app_namespace" {
  type        = string
  description = "Kubernetes namespace for ToggleMaster microservices"
  default     = "togglemaster"
}

variable "argocd_namespace" {
  type        = string
  description = "Kubernetes namespace where ArgoCD is installed"
  default     = "argocd"
}

variable "argocd_apps_chart_version" {
  type        = string
  description = "Helm chart version for argocd-apps bootstrap chart"
  default     = "2.0.2"
}

variable "gitops_repo_url" {
  type        = string
  description = "Git repository URL containing the gitops/ manifests for ArgoCD App-of-Apps bootstrap"
  default     = ""
}

variable "gitops_target_revision" {
  type        = string
  description = "Git branch or revision tracked by ArgoCD"
  default     = "master"
}

variable "gitops_apps_path" {
  type        = string
  description = "Path inside the Git repository containing ArgoCD Application manifests"
  default     = "gitops/argocd/apps"
}

variable "ecr_repository_prefix" {
  type        = string
  description = "ECR repository prefix used by ToggleMaster microservices"
  default     = "togglemaster"
}

variable "ecr_repository_urls" {
  type        = map(string)
  description = "Map of microservice names to ECR repository URLs (enforces DAG ordering after ecr)"
  default     = {}
}

variable "github_repository" {
  type        = string
  description = "GitHub repository in 'owner/repo' format used to trigger Day-0 CI workflows"
  default     = "T0LED0/fiap"
}

variable "github_token" {
  type        = string
  description = "GitHub token with workflow dispatch permissions (loaded from GITHUB_TOKEN or gh auth token)"
  default     = ""
  sensitive   = true
}

variable "configured_github_secrets" {
  type        = list(string)
  description = "List of GitHub Actions secrets synced by github-actions-config (enforces DAG ordering after github-actions-config)"
  default     = []
}

variable "auto_trigger_ci" {
  type        = bool
  description = "Automatically trigger missing microservice CI workflows and wait for ECR push + GitOps bump before ArgoCD sync"
  default     = false
}

variable "ci_wait_timeout_seconds" {
  type        = number
  description = "Maximum time in seconds to wait for Day-0 CI pipelines to complete"
  default     = 900
}
