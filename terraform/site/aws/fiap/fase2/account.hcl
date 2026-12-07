locals {
  region       = "us-east-1"
  az           = "us-east-1a"
  az_secondary = "us-east-1b"

  common_tags = {
    owner          = "grupo-23"
    tech-challenge = "fase-2"
    application    = "togglemaster"
  }
}
