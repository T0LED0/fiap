include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "${dirname(find_in_parent_folders("root.hcl"))}/../../../modules/aws/github-actions-config"
}

dependency "github_oidc" {
  config_path = "../github-oidc"

  mock_outputs = {
    github_actions_role_arn = "arn:aws:iam::000000000000:role/togglemaster-fase3-github-actions-ecr-role"
  }
}

dependency "cluster_addons" {
  config_path = "../cluster-addons"

  mock_outputs = {
    traefik_base_url   = "http://mock-traefik-nlb.elb.us-east-2.amazonaws.com"
    defectdojo_url     = "http://mock-defectdojo-nlb.elb.us-east-2.amazonaws.com"
    defectdojo_api_key = "mock-defectdojo-api-token"
  }
}

inputs = {
  enable_github_sync = get_env("ENABLE_GITHUB_SYNC", "true") == "true"
  github_repository  = get_env("GITHUB_REPOSITORY", "T0LED0/fiap")
  github_token       = get_env("GITHUB_TOKEN", "")
  aws_region         = get_env("AWS_DEFAULT_REGION", "us-east-2")

  aws_role_to_assume    = dependency.github_oidc.outputs.github_actions_role_arn
  aws_access_key_id     = get_env("AWS_LAB_ROLE_ARN", "") != "" ? get_env("AWS_ACCESS_KEY_ID", "") : ""
  aws_secret_access_key = get_env("AWS_LAB_ROLE_ARN", "") != "" ? get_env("AWS_SECRET_ACCESS_KEY", "") : ""
  aws_session_token     = get_env("AWS_LAB_ROLE_ARN", "") != "" ? get_env("AWS_SESSION_TOKEN", "") : ""
  defectdojo_url        = dependency.cluster_addons.outputs.defectdojo_url
  defectdojo_api_key    = dependency.cluster_addons.outputs.defectdojo_api_key
  eks_base_url          = dependency.cluster_addons.outputs.traefik_base_url
}
