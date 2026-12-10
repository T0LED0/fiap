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

variable "enable_github_sync" {
  type        = bool
  description = "Automatically sync GitHub Actions secrets and variables via the GitHub provider"
  default     = true
}

variable "github_repository" {
  type        = string
  description = "Target GitHub repository in 'owner/repo' format"
  default     = "T0LED0/fiap"
}

variable "github_token" {
  type        = string
  description = "GitHub PAT with Actions Secrets & Variables write permissions (loaded from GITHUB_TOKEN)"
  default     = ""
  sensitive   = true
}

variable "aws_region" {
  type        = string
  description = "AWS region synced to GitHub Actions Variable AWS_REGION"
  default     = "us-east-2"
}

variable "aws_role_to_assume" {
  type        = string
  description = "IAM Role ARN from github-oidc synced to GitHub Actions Secret AWS_ROLE_TO_ASSUME"
  default     = ""
}

variable "aws_access_key_id" {
  type        = string
  description = "Fallback AWS_ACCESS_KEY_ID synced ONLY when aws_role_to_assume is empty (AWS Academy LabRole mode)"
  default     = ""
  sensitive   = true
}

variable "aws_secret_access_key" {
  type        = string
  description = "Fallback AWS_SECRET_ACCESS_KEY synced ONLY when aws_role_to_assume is empty (AWS Academy LabRole mode)"
  default     = ""
  sensitive   = true
}

variable "aws_session_token" {
  type        = string
  description = "Fallback AWS_SESSION_TOKEN synced ONLY when aws_role_to_assume is empty (AWS Academy LabRole mode)"
  default     = ""
  sensitive   = true
}

variable "defectdojo_url" {
  type        = string
  description = "Public DefectDojo URL synced to GitHub Actions Secret DEFECTDOJO_URL"
  default     = ""
}

variable "defectdojo_api_key" {
  type        = string
  description = "DefectDojo API v2 token synced to GitHub Actions Secret DEFECTDOJO_API_KEY"
  default     = ""
  sensitive   = true
}

variable "eks_base_url" {
  type        = string
  description = "Public Traefik NLB URL synced to GitHub Actions Variable EKS_BASE_URL for live DAST"
  default     = ""
}
