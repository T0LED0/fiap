include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "${dirname(find_in_parent_folders("root.hcl"))}/../../../modules/aws/github-oidc"
}

dependency "ecr" {
  config_path = "../ecr"

  mock_outputs = {
    repository_arns = {
      "auth-service"       = "arn:aws:ecr:us-east-2:000000000000:repository/togglemaster/auth-service"
      "flag-service"       = "arn:aws:ecr:us-east-2:000000000000:repository/togglemaster/flag-service"
      "targeting-service"  = "arn:aws:ecr:us-east-2:000000000000:repository/togglemaster/targeting-service"
      "evaluation-service" = "arn:aws:ecr:us-east-2:000000000000:repository/togglemaster/evaluation-service"
      "analytics-service"  = "arn:aws:ecr:us-east-2:000000000000:repository/togglemaster/analytics-service"
    }
  }
}

inputs = {
  enable_github_oidc   = true
  create_oidc_provider = get_env("CREATE_GITHUB_OIDC_PROVIDER", "true") == "true"
  github_repository    = get_env("GITHUB_REPOSITORY", "T0LED0/fiap")
  github_branch        = get_env("GITHUB_BRANCH", "master")
  ecr_repository_arns  = values(dependency.ecr.outputs.repository_arns)
  lab_role_arn         = get_env("AWS_LAB_ROLE_ARN", "")
}
