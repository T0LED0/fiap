include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "${dirname(find_in_parent_folders("root.hcl"))}/../../../modules/aws/dynamodb"
}

inputs = {
  table_name   = "ToggleMasterAnalytics"
  billing_mode = "PAY_PER_REQUEST"
}
