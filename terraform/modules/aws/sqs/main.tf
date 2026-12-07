# Fila SQS Standard para envio de eventos (evaluation-service -> analytics-service)
resource "aws_sqs_queue" "events" {
  name                       = var.queue_name
  visibility_timeout_seconds = var.visibility_timeout_seconds
  message_retention_seconds  = var.message_retention_seconds

  tags = {
    Name        = var.queue_name
    Environment = var.environment
    Project     = var.project_name
  }
}
