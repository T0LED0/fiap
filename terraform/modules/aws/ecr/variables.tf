variable "repository_names" {
  type        = list(string)
  description = "List of microservice repository names"
  default = [
    "auth-service",
    "flag-service",
    "targeting-service",
    "evaluation-service",
    "analytics-service"
  ]
}

variable "repository_prefix" {
  type        = string
  description = "Prefix for ECR repository names"
  default     = "togglemaster"
}

variable "project_name" {
  type        = string
  description = "Project name"
  default     = "togglemaster"
}

variable "environment" {
  type        = string
  description = "Deployment environment"
  default     = "fiap"
}

variable "image_tag_mutability" {
  type        = string
  description = "Tag mutability setting for ECR repositories (IMMUTABLE recommended for commit-SHA tags)"
  default     = "IMMUTABLE"
}

variable "max_image_count" {
  type        = number
  description = "Maximum number of images to retain per ECR repository (lifecycle policy)"
  default     = 15
}
