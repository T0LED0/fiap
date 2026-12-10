include "root" {
  path   = find_in_parent_folders("root.hcl")
  expose = true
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
  env_cidr    = get_env("EKS_API_ALLOWED_CIDR", "")
  detected_ip = local.env_cidr != "" ? "" : trimspace(run_cmd("--terragrunt-quiet", "sh", "-c", "curl -fsS -m 5 https://checkip.amazonaws.com 2>/dev/null || echo 0.0.0.0"))
  api_cidr    = local.env_cidr != "" ? local.env_cidr : (local.detected_ip == "0.0.0.0" || local.detected_ip == "" ? "0.0.0.0/0" : "${local.detected_ip}/32")
  enable_nat  = get_env("ENABLE_NAT_GATEWAY", "false") == "true"
}

inputs = {
  public_access_cidrs = [local.api_cidr]
  cluster_name        = include.root.locals.cluster_name
  cluster_version     = ""
  subnet_ids          = concat(dependency.vpc.outputs.public_subnet_ids, dependency.vpc.outputs.private_subnet_ids)
  node_subnet_ids     = local.enable_nat ? dependency.vpc.outputs.private_subnet_ids : dependency.vpc.outputs.public_subnet_ids
  capacity_type       = "SPOT"
  free_tier_only      = false
  node_architecture   = "x86_64"
  node_vcpus          = [2]
  node_memory_gib     = [4]
  instance_types      = ["t3a.medium", "t3.medium"]
  desired_size        = 2
  min_size            = 2
  max_size            = 3

  # Vazio para IAM Roles dedicadas (Conta Padrão) ou ARN da LabRole (AWS Academy)
  lab_role_arn = get_env("AWS_LAB_ROLE_ARN", "")
}
