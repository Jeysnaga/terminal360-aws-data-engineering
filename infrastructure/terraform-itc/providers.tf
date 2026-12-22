terraform {
  required_version = ">= 1.10.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.0"
    }
  }
  backend "s3" {
    bucket              = "jeya-terminal360-itc-tfstate-743737183475"
    key                 = "terminal360/itc/terraform.tfstate"
    region              = "eu-west-2"
    encrypt             = true
    use_lockfile        = true
    allowed_account_ids = ["743737183475"]
  }
}

provider "aws" {
  region              = var.region
  profile             = var.aws_profile == "" ? null : var.aws_profile
  allowed_account_ids = ["743737183475"]
  default_tags {
    tags = {
      Project     = "Terminal360"
      Environment = "itc"
      Owner       = "Jeya"
      ManagedBy   = "Terraform"
    }
  }
}
