variable "project_name" {
  description = "Project resource naming prefix"
  type        = string
}

variable "vpc_id" {
  description = "VPC used by AWS Glue"
  type        = string
}

variable "rds_security_group_id" {
  description = "Security group ID of the PostgreSQL database"
  type        = string
}
