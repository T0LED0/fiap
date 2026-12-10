include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "${dirname(find_in_parent_folders("root.hcl"))}/../../../modules/aws/elasticache"
}

dependency "vpc" {
  config_path = "../vpc"

  mock_outputs = {
    private_subnet_ids = ["mock-subnet-1", "mock-subnet-2"]
  }
}

dependency "security_groups" {
  config_path = "../security-groups"

  mock_outputs = {
    elasticache_sg_id = "mock-redis-sg-id"
  }
}

inputs = {
  private_subnet_ids = dependency.vpc.outputs.private_subnet_ids
  elasticache_sg_id  = dependency.security_groups.outputs.elasticache_sg_id
  node_type          = "cache.t4g.micro"
  redis_version      = "7.1"
}
