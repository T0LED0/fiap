variable "admin_principal_arns" {
  type        = list(string)
  description = "ARNs (root, IAM user ou role) com acesso admin ao cluster. Se vazio, usa o root da conta."
  default     = []
}
