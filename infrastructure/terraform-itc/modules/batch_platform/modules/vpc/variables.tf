variable "project_name" {
  description = "Name of the project"
  type        = string
}

variable "vpc_cidr" {
  description = "CIDR block for the Terminal360 VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "private_subnet_cidrs" {
  description = "CIDR blocks for private subnets"
  type        = list(string)
  default     = ["10.0.1.0/24", "10.0.2.0/24"]
}

variable "availability_zones" {
  description = "Availability zones for private subnets"
  type        = list(string)
  default     = ["eu-west-2a", "eu-west-2b"]
}

variable "region" {
  description = "AWS deployment region"
  type        = string
  default     = "eu-west-2"
}

variable "enable_temporary_public_access" {
  description = "Enable temporary internet routing for database migration"
  type        = bool
  default     = false
}
