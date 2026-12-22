variable "project_name" {
  description = "Project name used for resource naming"
  type        = string
}

variable "vpc_id" {
  description = "VPC ID for the PostgreSQL instance"
  type        = string
}

variable "subnet_ids" {
  description = "Subnets for the RDS subnet group"
  type        = list(string)
}

variable "db_name" {
  description = "PostgreSQL database name"
  type        = string
  default     = "terminal360_db"
}

variable "db_username" {
  description = "Master database username"
  type        = string
  default     = "terminal360_admin"
}

variable "instance_class" {
  description = "RDS instance type"
  type        = string
  default     = "db.t4g.micro"
}

variable "allocated_storage" {
  description = "Database storage in GB"
  type        = number
  default     = 20
}

variable "publicly_accessible" {
  description = "Enable temporary public access to RDS"
  type        = bool
  default     = false
}

variable "allowed_client_cidr" {
  description = "Approved client IPv4 CIDR for temporary database access"
  type        = string
  default     = null
}
