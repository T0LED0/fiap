# Auth DB Outputs
output "auth_db_endpoint" {
  value       = aws_db_instance.auth.endpoint
  description = "Auth service database endpoint (host:port)"
}

output "auth_db_address" {
  value       = aws_db_instance.auth.address
  description = "Auth service database address"
}

output "auth_db_name" {
  value       = aws_db_instance.auth.db_name
  description = "Auth service database name"
}

# Flags DB Outputs
output "flags_db_endpoint" {
  value       = aws_db_instance.flags.endpoint
  description = "Flag service database endpoint (host:port)"
}

output "flags_db_address" {
  value       = aws_db_instance.flags.address
  description = "Flag service database address"
}

output "flags_db_name" {
  value       = aws_db_instance.flags.db_name
  description = "Flag service database name"
}

# Targeting DB Outputs
output "targeting_db_endpoint" {
  value       = aws_db_instance.targeting.endpoint
  description = "Targeting service database endpoint (host:port)"
}

output "targeting_db_address" {
  value       = aws_db_instance.targeting.address
  description = "Targeting service database address"
}

output "targeting_db_name" {
  value       = aws_db_instance.targeting.db_name
  description = "Targeting service database name"
}

# Common credentials
output "db_user" {
  value       = var.db_user
  description = "PostgreSQL master username"
}

output "db_password" {
  value       = local.password
  description = "PostgreSQL master password"
  sensitive   = true
}

# Connection URLs ready for Kubernetes Secrets
output "rds_auth_url" {
  value       = "postgres://${var.db_user}:${local.password}@${aws_db_instance.auth.endpoint}/auth_db"
  description = "Full connection URL for auth-service"
  sensitive   = true
}

output "rds_flags_url" {
  value       = "postgres://${var.db_user}:${local.password}@${aws_db_instance.flags.endpoint}/flags_db"
  description = "Full connection URL for flag-service"
  sensitive   = true
}

output "rds_targeting_url" {
  value       = "postgres://${var.db_user}:${local.password}@${aws_db_instance.targeting.endpoint}/targeting_db"
  description = "Full connection URL for targeting-service"
  sensitive   = true
}
