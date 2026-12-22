output "connection_name" {
  description = "Name of the Glue PostgreSQL connection"
  value       = aws_glue_connection.postgresql.name
}

output "connection_arn" {
  description = "ARN of the Glue PostgreSQL connection"
  value       = aws_glue_connection.postgresql.arn
}
