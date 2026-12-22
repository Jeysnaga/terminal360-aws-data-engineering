output "db_instance_identifier" {
  description = "RDS instance identifier"
  value       = aws_db_instance.postgresql.identifier
}

output "db_address" {
  description = "PostgreSQL database hostname"
  value       = aws_db_instance.postgresql.address
}

output "db_port" {
  description = "PostgreSQL connection port"
  value       = aws_db_instance.postgresql.port
}

output "db_name" {
  description = "PostgreSQL database name"
  value       = aws_db_instance.postgresql.db_name
}

output "db_security_group_id" {
  description = "RDS security group ID"
  value       = aws_security_group.rds.id
}

output "db_master_secret_arn" {
  description = "RDS managed master credentials secret ARN"
  value       = aws_db_instance.postgresql.master_user_secret[0].secret_arn
}

output "db_subnet_group_name" {
  description = "RDS subnet group name"
  value       = aws_db_subnet_group.this.name
}
