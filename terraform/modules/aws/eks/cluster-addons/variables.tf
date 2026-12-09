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
  description = "AWS region where the EKS cluster and managed services run"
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

variable "cluster_oidc_issuer_url" {
  type        = string
  description = "EKS cluster OIDC issuer URL"
}

variable "lab_role_arn" {
  type        = string
  description = "AWS Academy LabRole ARN (when set, OIDC/IRSA IAM creation is skipped)"
  default     = ""
}

variable "rds_auth_url" {
  type        = string
  description = "PostgreSQL connection URL for auth-service"
  sensitive   = true
}

variable "rds_flags_url" {
  type        = string
  description = "PostgreSQL connection URL for flag-service"
  sensitive   = true
}

variable "rds_targeting_url" {
  type        = string
  description = "PostgreSQL connection URL for targeting-service"
  sensitive   = true
}

variable "redis_url" {
  type        = string
  description = "ElastiCache Redis connection URL for evaluation-service"
}

variable "sqs_queue_url" {
  type        = string
  description = "SQS queue URL for evaluation-service and analytics-service"
}

variable "sqs_queue_arn" {
  type        = string
  description = "SQS queue ARN for least-privilege IRSA policy"
}

variable "dynamodb_table_name" {
  type        = string
  description = "DynamoDB table name for analytics-service"
}

variable "master_key" {
  type        = string
  description = "Master key for auth-service admin endpoints (generated randomly if empty)"
  default     = ""
  sensitive   = true
}

variable "service_api_key" {
  type        = string
  description = "Internal service API key for evaluation-service (generated randomly if empty)"
  default     = ""
  sensitive   = true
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

variable "argocd_service_type" {
  type        = string
  description = "Kubernetes Service type for argocd-server (ClusterIP for port-forward or LoadBalancer)"
  default     = "ClusterIP"
}

variable "gitops_repo_url" {
  type        = string
  description = "Git repository URL containing the gitops/ manifests for ArgoCD App-of-Apps bootstrap (leave empty to skip root app bootstrap)"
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

variable "metrics_server_chart_version" {
  type        = string
  description = "Helm chart version for metrics-server"
  default     = "3.12.2"
}

variable "eso_chart_version" {
  type        = string
  description = "Helm chart version for external-secrets"
  default     = "0.14.3"
}

variable "keda_chart_version" {
  type        = string
  description = "Helm chart version for keda"
  default     = "2.16.1"
}

variable "traefik_chart_version" {
  type        = string
  description = "Helm chart version for traefik"
  default     = "34.4.1"
}

variable "argocd_chart_version" {
  type        = string
  description = "Helm chart version for argo-cd"
  default     = "7.8.2"
}

variable "argocd_apps_chart_version" {
  type        = string
  description = "Helm chart version for argocd-apps bootstrap chart"
  default     = "2.0.2"
}

variable "enable_defectdojo" {
  type        = bool
  description = "Install OWASP DefectDojo vulnerability management platform on EKS"
  default     = true
}

variable "defectdojo_namespace" {
  type        = string
  description = "Kubernetes namespace where DefectDojo is installed"
  default     = "defectdojo"
}

variable "defectdojo_chart_version" {
  type        = string
  description = "Helm chart version for OWASP DefectDojo"
  default     = "1.9.75"
}

variable "defectdojo_service_type" {
  type        = string
  description = "Kubernetes Service type for defectdojo-django (LoadBalancer for CI ingestion or ClusterIP for port-forward)"
  default     = "LoadBalancer"
}

variable "defectdojo_host" {
  type        = string
  description = "Default host setting for DefectDojo chart"
  default     = "defectdojo.local"
}

variable "defectdojo_persistence_enabled" {
  type        = bool
  description = "Enable PVC persistence for embedded PostgreSQL/Valkey (requires AWS EBS CSI Driver if true)"
  default     = false
}
