output "cluster_name" {
  value       = aws_eks_cluster.main.name
  description = "EKS cluster name"
}

output "cluster_endpoint" {
  value       = aws_eks_cluster.main.endpoint
  description = "EKS API server endpoint"
}

output "cluster_certificate_authority_data" {
  value       = aws_eks_cluster.main.certificate_authority[0].data
  description = "Base64 encoded certificate data required to communicate with the cluster"
}

output "cluster_arn" {
  value       = aws_eks_cluster.main.arn
  description = "EKS cluster ARN"
}

output "node_group_arn" {
  value       = aws_eks_node_group.main.arn
  description = "EKS node group ARN"
}

output "cluster_oidc_issuer_url" {
  value       = aws_eks_cluster.main.identity[0].oidc[0].issuer
  description = "The URL on the EKS cluster for the OpenID Connect identity provider"
}

output "selected_instance_types" {
  value       = local.selected_instance_types
  description = "Pool of EC2 Spot instance types dynamically matched by hardware requirements"
}
