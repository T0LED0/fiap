variable "vpc_cidr" {
  type        = string
  description = "The CIDR block for the VPC"
  default     = "10.10.0.0/16"
}

variable "project_name" {
  type        = string
  description = "Name of the project to be used in resource tags"
  default     = "togglemaster"
}

variable "environment" {
  type        = string
  description = "Deployment environment (e.g. fiap, dev, prd)"
  default     = "fiap"
}

variable "cluster_name" {
  type        = string
  description = "Name of the EKS cluster for subnet tagging"
  default     = "togglemaster-cluster"
}

variable "public_subnet_cidrs" {
  type        = list(string)
  description = "CIDR blocks for public subnets (at least 2 in different AZs for EKS Load Balancers)"
  default     = ["10.10.253.0/24", "10.10.254.0/24"]
}

variable "private_subnet_cidrs" {
  type        = list(string)
  description = "CIDR blocks for private subnets (at least 2 in different AZs for RDS, ElastiCache e Pods)"
  default     = ["10.10.11.0/24", "10.10.12.0/24"]
}

variable "availability_zones" {
  type        = list(string)
  description = "Availability zones to deploy subnets. If empty, the first available AZs in the region will be used."
  default     = []
}

variable "enable_nat_gateway" {
  type        = bool
  description = "Provision a NAT Gateway + EIP for private subnet outbound internet (set false in lab/demo to save ~$36.50/mo)"
  default     = false
}
