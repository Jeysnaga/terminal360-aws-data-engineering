variable "project_name" {
  description = "Terminal360 project name"
  type        = string
}

variable "vpc_id" {
  description = "Existing VPC ID"
  type        = string
}

variable "subnet_id" {
  description = "Subnet for interface endpoints"
  type        = string
}

variable "glue_security_group_id" {
  description = "Security group used by Glue jobs"
  type        = string
}

variable "region" {
  description = "AWS deployment region"
  type        = string
}

variable "glue_role_arn" {
  description = "IAM role authorised to access endpoints"
  type        = string
}

variable "secret_arn" {
  description = "PostgreSQL secret ARN"
  type        = string
}

variable "connection_arn" {
  description = "Glue JDBC connection ARN"
  type        = string
}

variable "private_dns_enabled" {
  description = "Enable private DNS for interface endpoints"
  type        = bool
  default     = false
}
