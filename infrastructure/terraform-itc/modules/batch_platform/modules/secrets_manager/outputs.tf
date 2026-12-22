output "secret_arn" {
  description = "PostgreSQL credentials secret ARN"
  value       = aws_secretsmanager_secret.postgresql.arn
}

output "secret_name" {
  description = "PostgreSQL credentials secret name"
  value       = aws_secretsmanager_secret.postgresql.name
}
