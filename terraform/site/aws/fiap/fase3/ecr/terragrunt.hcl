include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "${dirname(find_in_parent_folders("root.hcl"))}/../../../modules/aws/ecr"
}

inputs = {
  repository_prefix    = "togglemaster"
  image_tag_mutability = "IMMUTABLE"
  max_image_count      = 15
  repository_names = [
    "auth-service",
    "flag-service",
    "targeting-service",
    "evaluation-service",
    "analytics-service"
  ]
}
