include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "${dirname(find_in_parent_folders("root.hcl"))}/../../../modules/aws/eks"
}

dependency "vpc" {
  config_path = "../vpc"

  mock_outputs = {
    public_subnet_ids  = ["mock-public-1", "mock-public-2"]
    private_subnet_ids = ["mock-private-1", "mock-private-2"]
  }
}

dependency "security_groups" {
  config_path = "../security-groups"

  mock_outputs = {
    eks_nodes_sg_id = "mock-eks-sg-id"
  }
}

locals {
  # Descobre o IP público atual; pode ser sobrescrito com EKS_API_ALLOWED_CIDR (ex: 203.0.113.10/32)
  detected_ip = trimspace(run_cmd("sh", "-c", "curl -fsS -m 10 https://checkip.amazonaws.com"))
  api_cidr    = get_env("EKS_API_ALLOWED_CIDR", "${local.detected_ip}/32")
}

inputs = {
  public_access_cidrs = [local.api_cidr]
  cluster_name        = "togglemaster-cluster"
  cluster_version     = ""
  subnet_ids          = concat(dependency.vpc.outputs.public_subnet_ids, dependency.vpc.outputs.private_subnet_ids)
  node_subnet_ids     = dependency.vpc.outputs.private_subnet_ids
  capacity_type       = "SPOT"
  free_tier_only      = true
  node_architecture   = "x86_64"
  node_vcpus          = [2]
  node_memory_gib     = [4, 8]
  instance_types      = []
  desired_size        = 3
  min_size            = 2
  max_size            = 4

  # Deixe vazio para criar roles dedicadas (conta padrão) ou passe o ARN da LabRole (AWS Academy)
  lab_role_arn = get_env("AWS_LAB_ROLE_ARN", "")
}
