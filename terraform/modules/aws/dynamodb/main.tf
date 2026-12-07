# Tabela DynamoDB para telemetria e auditoria (analytics-service)
resource "aws_dynamodb_table" "analytics" {
  name         = var.table_name
  billing_mode = var.billing_mode
  hash_key     = "event_id"

  attribute {
    name = "event_id"
    type = "S"
  }

  point_in_time_recovery {
    enabled = false
  }

  tags = {
    Name        = var.table_name
    Service     = "analytics-service"
    Environment = var.environment
    Project     = var.project_name
  }
}
