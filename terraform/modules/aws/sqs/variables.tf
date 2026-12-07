variable "queue_name" {
  type        = string
  description = "Name of the standard SQS queue"
  default     = "togglemaster-events"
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

variable "visibility_timeout_seconds" {
  type        = number
  description = "Visibility timeout in seconds"
  default     = 30
}

variable "message_retention_seconds" {
  type        = number
  description = "Message retention in seconds"
  default     = 86400
}
