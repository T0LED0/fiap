locals {
  region       = "us-east-2"
  az           = "us-east-2a"
  az_secondary = "us-east-2b"

  common_tags = {
    owner          = "grupo-23"
    tech-challenge = "fase-3"
    application    = "togglemaster"
    managed-by     = "terragrunt"
  }
}
