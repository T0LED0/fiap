variable "cluster_name" {
  type        = string
  description = "Name of the EKS cluster"
  default     = "togglemaster-cluster"
}

variable "cluster_version" {
  type        = string
  description = "Kubernetes version for the EKS cluster (leave empty to use AWS default Standard Support version)"
  default     = ""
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

variable "subnet_ids" {
  type        = list(string)
  description = "Subnet IDs for the EKS control plane (at least 2 in different AZs)"
}

variable "node_subnet_ids" {
  type        = list(string)
  description = "Subnet IDs for EKS worker nodes (public or private)"
}

variable "free_tier_only" {
  type        = bool
  description = "Restrict dynamic EC2 instance selection to AWS Free Tier eligible instance types (free-tier-eligible = true)"
  default     = true
}

variable "node_architecture" {
  type        = string
  description = "CPU architecture for EKS worker nodes (x86_64 or arm64 for AWS Graviton)"
  default     = "x86_64"
}

variable "node_vcpus" {
  type        = list(number)
  description = "Required vCPU count(s) for dynamic Spot instance selection (e.g. [2] for 2 vCPUs)"
  default     = [2]
}

variable "node_memory_gib" {
  type        = list(number)
  description = "Required RAM in GiB for dynamic Spot instance selection (e.g. [4, 8] for 4 GiB and 8 GiB RAM)"
  default     = [4, 8]
}

variable "instance_types" {
  type        = list(string)
  description = "Explicit EC2 instance types for EKS worker nodes. Leave empty ([]) to dynamically select Spot-compatible instances matching node_vcpus, node_memory_gib, and node_architecture."
  default     = []
}

variable "capacity_type" {
  type        = string
  description = "Type of capacity associated with the EKS Node Group (ON_DEMAND or SPOT)"
  default     = "SPOT"
}

variable "desired_size" {
  type        = number
  description = "Desired number of worker nodes"
  default     = 2
}

variable "min_size" {
  type        = number
  description = "Minimum number of worker nodes"
  default     = 1
}

variable "max_size" {
  type        = number
  description = "Maximum number of worker nodes"
  default     = 4
}

variable "lab_role_arn" {
  type        = string
  description = "Optional ARN of AWS Academy LabRole. If empty, dedicated IAM roles will be created."
  default     = ""
}
