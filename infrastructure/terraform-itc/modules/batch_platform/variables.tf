variable "project_name" {
  description = "Terminal360 project name"
  type        = string
  default     = "jeya-terminal360-itc"
}

variable "region" {
  description = "AWS deployment region"
  type        = string
  default     = "eu-west-2"
}

variable "enable_temporary_public_access" {
  description = "Temporarily enable restricted public database access"
  type        = bool
  default     = false
}

variable "allowed_client_cidr" {
  description = "Approved client IPv4 address"
  type        = string
  default     = null

  validation {
    condition = var.allowed_client_cidr == null ? true : (
      can(cidrnetmask(var.allowed_client_cidr)) &&
      endswith(var.allowed_client_cidr, "/32")
    )
    error_message = "Client CIDR must be a valid IPv4 /32 address."
  }
}

variable "enable_source_bootstrap" {
  type    = bool
  default = false
}
variable "redshift_monthly_rpu_hours" {
  type    = number
  default = 100
}
