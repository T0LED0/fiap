include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "${dirname(find_in_parent_folders("root.hcl"))}/../../../modules/aws/rds"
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
    rds_sg_id = "mock-rds-sg-id"
  }
}

inputs = {
  private_subnet_ids   = dependency.vpc.outputs.private_subnet_ids
  rds_sg_id            = dependency.security_groups.outputs.rds_sg_id
  db_user              = "postgres"
  db_instance_class    = "db.t4g.micro"
  db_allocated_storage = 20
  postgres_version     = "15"
}
