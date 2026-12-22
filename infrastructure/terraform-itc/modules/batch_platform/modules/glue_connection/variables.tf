variable "project_name" {
  description = "Project resource naming prefix"
  type        = string
}

variable "db_endpoint" {
  description = "PostgreSQL database endpoint"
  type        = string
}

variable "db_port" {
  description = "PostgreSQL database port"
  type        = number
}

variable "db_name" {
  description = "PostgreSQL database name"
  type        = string
}

variable "secret_arn" {
  description = "Secrets Manager credentials ARN"
  type        = string
}

variable "subnet_id" {
  description = "Subnet used by AWS Glue"
  type        = string
}

variable "availability_zone" {
  description = "Availability Zone used by AWS Glue"
  type        = string
}

variable "security_group_id" {
  description = "Glue security group ID"
  type        = string
}
