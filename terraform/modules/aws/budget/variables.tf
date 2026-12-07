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

variable "limit_amount" {
  type        = string
  description = "Monthly cost budget limit in USD"
  default     = "30"
}

variable "notification_emails" {
  type        = list(string)
  description = "List of email addresses to notify when budget thresholds are exceeded"
}
