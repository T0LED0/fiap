provider "github" {
  token = var.github_token != "" ? var.github_token : null
  owner = local.github_owner != "" ? local.github_owner : null
}
