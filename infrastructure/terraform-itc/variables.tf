variable "region" {
  type    = string
  default = "eu-west-2"
  validation {
    condition     = var.region == "eu-west-2"
    error_message = "This deployment targets London only."
  }
}
variable "aws_profile" {
  description = "Empty uses the AWS credential chain. Set to aws-data-engineering-jeya for local SSO."
  type        = string
  default     = ""
}
variable "project_name" {
  type    = string
  default = "jeya-terminal360-itc"
  validation {
    condition     = var.project_name == "jeya-terminal360-itc"
    error_message = "Use the dedicated ITC prefix."
  }
}
variable "pipeline_notification_email" {
  type      = string
  default   = null
  sensitive = true
}
variable "enable_source_bootstrap" {
  description = "Temporarily provision the private database administrator bootstrap job."
  type        = bool
  default     = false
}
variable "enable_streaming" {
  type    = bool
  default = false
}
variable "enable_stream_schedule" {
  type    = bool
  default = false
}
variable "enable_batch_schedule" {
  type    = bool
  default = false
}
variable "enable_quicksight" {
  type    = bool
  default = false
}
variable "quicksight_secret_arn" {
  description = "Existing Secrets Manager ARN for a read-only Redshift user. Never pass the password to Terraform."
  type        = string
  default     = null
}
variable "quicksight_principal_arn" {
  description = "Existing QuickSight user or group ARN for dataset access."
  type        = string
  default     = null
}
variable "redshift_monthly_rpu_hours" {
  type    = number
  default = 100
}
