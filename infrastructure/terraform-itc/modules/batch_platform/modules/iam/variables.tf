variable "project_name" {
  description = "Project resource naming prefix"
  type        = string
}

variable "bucket_arn" {
  description = "Terminal360 S3 data lake ARN"
  type        = string
}

variable "secret_arn" {
  description = "ARN of the database credentials secret accessible by Glue"
  type        = string
}
