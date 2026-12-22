module "vpc" {
  source                         = "./modules/vpc"
  enable_temporary_public_access = var.enable_temporary_public_access

  project_name = var.project_name
  region       = var.region

  vpc_cidr             = "10.0.0.0/16"
  private_subnet_cidrs = ["10.0.1.0/24", "10.0.2.0/24"]
  availability_zones   = ["eu-west-2a", "eu-west-2b"]
}

data "aws_caller_identity" "current" {}

module "s3" {
  source = "./modules/s3"

  bucket_name = "${var.project_name}-datalake-${data.aws_caller_identity.current.account_id}"
}

module "rds" {
  source     = "./modules/rds"
  depends_on = [module.vpc]

  project_name        = var.project_name
  vpc_id              = module.vpc.vpc_id
  subnet_ids          = module.vpc.private_subnet_ids
  db_name             = "terminal360_db"
  db_username         = "terminal360_admin"
  instance_class      = "db.t4g.micro"
  allocated_storage   = 20
  publicly_accessible = false
  allowed_client_cidr = var.allowed_client_cidr
}

module "secrets_manager" {
  source = "./modules/secrets_manager"

  project_name  = var.project_name
  secret_suffix = "glue-postgresql"
}

module "iam" {
  source = "./modules/iam"

  project_name = var.project_name
  bucket_arn   = module.s3.bucket_arn
  secret_arn   = module.secrets_manager.secret_arn
}

module "glue_network" {
  source = "./modules/glue_network"

  project_name          = var.project_name
  vpc_id                = module.vpc.vpc_id
  rds_security_group_id = module.rds.db_security_group_id
}

module "glue_connection" {
  source = "./modules/glue_connection"

  project_name      = var.project_name
  db_endpoint       = module.rds.db_address
  db_port           = module.rds.db_port
  db_name           = module.rds.db_name
  secret_arn        = module.secrets_manager.secret_arn
  subnet_id         = module.vpc.private_subnet_ids[0]
  availability_zone = module.vpc.availability_zones[0]
  security_group_id = module.glue_network.glue_security_group_id
}




module "glue_diagnostic" {
  source = "./modules/glue_diagnostic"

  project_name  = var.project_name
  bucket_name   = module.s3.bucket_name
  glue_role_arn = module.iam.glue_role_arn

  script_path = "${path.root}/../../src/diagnostics/glue_diagnostic_itc.py"

  region                     = var.region
  diagnostic_connection_name = module.glue_connection.connection_name
  secret_arn                 = module.secrets_manager.secret_arn

  connection_name = null
}

module "glue_jdbc_test" {
  source = "./modules/glue_jdbc_test"

  project_name    = var.project_name
  bucket_name     = module.s3.bucket_name
  glue_role_arn   = module.iam.glue_role_arn
  connection_name = module.glue_connection.connection_name

  script_path = "${path.root}/../../src/diagnostics/glue_jdbc_test.py"
}
