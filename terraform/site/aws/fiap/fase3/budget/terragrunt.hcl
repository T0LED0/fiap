include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "${dirname(find_in_parent_folders("root.hcl"))}/../../../modules/aws/budget"
}

inputs = {
  limit_amount = "30"
  notification_emails = [
    get_env("AWS_BUDGET_EMAIL", "alerts@example.com")
  ]
}
