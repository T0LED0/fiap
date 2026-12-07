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

variable "aws_region" {
  type        = string
  description = "AWS region where the EKS cluster and services are deployed"
  default     = "us-east-2"
}

variable "cluster_name" {
  type        = string
  description = "EKS cluster name"
}

variable "cluster_oidc_issuer_url" {
  type        = string
  description = "EKS cluster OIDC issuer URL"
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

variable "dynamodb_table_name" {
  type        = string
  description = "DynamoDB table name for analytics-service"
}

variable "ecr_repository_urls" {
  type        = map(string)
  description = "Map of microservice names to ECR repository URLs"
}

variable "image_tag" {
  type        = string
  description = "Explicit Docker image tag for all microservices (anti-latest)"
  default     = "1.0.0"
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

variable "k8s_manifests_dir" {
  type        = string
  description = "Absolute path to the Kustomize directory (fase-2/k8s)"
}

variable "app_source_dir" {
  type        = string
  description = "Absolute path to the microservices source directory (fase-2/app)"
}

variable "build_and_push_images" {
  type        = bool
  description = "Whether to automatically build and push the 5 microservice Docker images to ECR before applying Kustomize"
  default     = true
}
