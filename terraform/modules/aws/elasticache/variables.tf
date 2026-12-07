variable "private_subnet_ids" {
  type        = list(string)
  description = "Subnet IDs for ElastiCache Subnet Group (minimum 2 in different AZs)"
}

variable "elasticache_sg_id" {
  type        = string
  description = "Security group ID for ElastiCache Redis"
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

variable "node_type" {
  type        = string
  description = "Instance type for ElastiCache Redis"
  default     = "cache.t3.micro"
}

variable "redis_version" {
  type        = string
  description = "Redis engine version"
  default     = "7.1"
}
