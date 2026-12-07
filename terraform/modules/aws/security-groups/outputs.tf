output "eks_nodes_sg_id" {
  value       = aws_security_group.eks_nodes.id
  description = "Security Group ID for EKS worker nodes"
}

output "rds_sg_id" {
  value       = aws_security_group.rds.id
  description = "Security Group ID for RDS PostgreSQL instances"
}

output "elasticache_sg_id" {
  value       = aws_security_group.elasticache.id
  description = "Security Group ID for ElastiCache Redis"
}
