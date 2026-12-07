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

variable "enable_github_oidc" {
  type        = bool
  description = "Enable provisioning of GitHub Actions OIDC provider and IAM role"
  default     = true
}

variable "create_oidc_provider" {
  type        = bool
  description = "Create the GitHub OIDC provider in IAM (set false if token.actions.githubusercontent.com already exists in the AWS account)"
  default     = true
}

variable "github_repository" {
  type        = string
  description = "GitHub repository in 'owner/repo' format allowed to assume the ECR push role"
  default     = ""
}

variable "github_branch" {
  type        = string
  description = "Default branch allowed to push images to ECR"
  default     = "master"
}

variable "ecr_repository_arns" {
  type        = list(string)
  description = "List of Amazon ECR repository ARNs granted push/pull access"
}

variable "lab_role_arn" {
  type        = string
  description = "AWS Academy LabRole ARN (when set, IAM creation is skipped for Academy compatibility)"
  default     = ""
}
