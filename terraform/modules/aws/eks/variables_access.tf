variable "public_access_cidrs" {
  type        = list(string)
  description = "CIDRs autorizados a acessar o endpoint público da API do Kubernetes."
  default     = ["0.0.0.0/0"]
}
