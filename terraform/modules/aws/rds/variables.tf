variable "private_subnet_ids" {
  type        = list(string)
  description = "List of private subnet IDs for RDS Subnet Group (minimum 2 in different AZs)"
}

variable "rds_sg_id" {
  type        = string
  description = "Security group ID for RDS instances"
}

variable "project_name" {
  type        = string
  description = "Name of the project"
  default     = "togglemaster"
}

variable "environment" {
  type        = string
  description = "Deployment environment"
  default     = "fiap"
}

variable "db_user" {
  type        = string
  description = "Master username for PostgreSQL databases"
  default     = "postgres"
}

variable "db_password" {
  type        = string
  description = "Master password for PostgreSQL databases (optional, generated if empty)"
  default     = ""
  sensitive   = true
}

variable "db_instance_class" {
  type        = string
  description = "Instance type for RDS instances"
  default     = "db.t3.micro"
}

variable "db_allocated_storage" {
  type        = number
  description = "Allocated storage in GB"
  default     = 20
}

variable "postgres_version" {
  type        = string
  description = "PostgreSQL engine version (major or specific minor)"
  default     = "15"
}
