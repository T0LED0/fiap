output "queue_url" {
  value       = aws_sqs_queue.events.url
  description = "URL of the standard SQS queue"
}

output "queue_arn" {
  value       = aws_sqs_queue.events.arn
  description = "ARN of the standard SQS queue"
}

output "queue_name" {
  value       = aws_sqs_queue.events.name
  description = "Name of the standard SQS queue"
}
