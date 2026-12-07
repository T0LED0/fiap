output "table_name" {
  value       = aws_dynamodb_table.analytics.name
  description = "DynamoDB table name"
}

output "table_arn" {
  value       = aws_dynamodb_table.analytics.arn
  description = "DynamoDB table ARN"
}
