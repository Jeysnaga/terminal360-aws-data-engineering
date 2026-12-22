output "glue_security_group_id" {
  description = "Security group ID used by AWS Glue"
  value       = aws_security_group.glue.id
}

output "glue_security_group_name" {
  description = "Security group name used by AWS Glue"
  value       = aws_security_group.glue.name
}
