include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "${dirname(find_in_parent_folders("root.hcl"))}/../../../modules/aws/sqs"
}

inputs = {
  queue_name                 = "togglemaster-events"
  visibility_timeout_seconds = 30
  message_retention_seconds  = 86400
}
