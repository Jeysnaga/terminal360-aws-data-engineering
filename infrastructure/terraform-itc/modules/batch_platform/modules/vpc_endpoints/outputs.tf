output "endpoint_security_group_id" {
  description = "Security group ID for VPC endpoints"
  value       = aws_security_group.endpoints.id
}

output "glue_endpoint_id" {
  description = "Glue interface endpoint ID"
  value       = aws_vpc_endpoint.glue.id
}

output "glue_endpoint_dns_entries" {
  description = "Glue interface endpoint DNS entries"
  value       = aws_vpc_endpoint.glue.dns_entry
}

output "secrets_manager_endpoint_id" {
  description = "Secrets Manager interface endpoint ID"
  value       = aws_vpc_endpoint.secrets_manager.id
}

output "secrets_manager_endpoint_dns_entries" {
  description = "Secrets Manager interface endpoint DNS entries"
  value       = aws_vpc_endpoint.secrets_manager.dns_entry
}
