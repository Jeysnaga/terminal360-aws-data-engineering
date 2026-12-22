variable "project_name" {
  description = "Terminal360 project name"
  type        = string
}

variable "bucket_name" {
  description = "S3 data lake bucket name"
  type        = string
}

variable "glue_role_arn" {
  description = "IAM execution role ARN for Glue"
  type        = string
}

variable "script_path" {
  description = "Local path to the diagnostic Python script"
  type        = string
}

variable "connection_name" {
  description = "Optional Glue connection for VPC network access"
  type        = string
  default     = null
}


variable "region" {
  description = "AWS deployment region"
  type        = string
}

variable "diagnostic_connection_name" {
  description = "Glue connection to test"
  type        = string
}

variable "secret_arn" {
  description = "Secrets Manager secret ARN to test"
  type        = string
}
