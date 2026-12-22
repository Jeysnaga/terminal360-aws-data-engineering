resource "aws_s3_object" "watermark_script" {
  bucket      = module.s3.bucket_name
  key         = "scripts/bronze/initialize_watermarks.py"
  source      = "${path.root}/../../src/bronze/initialize_watermarks.py"
  source_hash = filemd5("${path.root}/../../src/bronze/initialize_watermarks.py")
}

resource "aws_s3_object" "rds_ca_certificate" {
  bucket      = module.s3.bucket_name
  key         = "scripts/certs/rds-ca-bundle.pem"
  source      = "${path.root}/../../config/rds-ca-bundle.pem"
  source_hash = filemd5("${path.root}/../../config/rds-ca-bundle.pem")
}

resource "aws_glue_job" "initialize_watermarks" {
  name         = "${var.project_name}-initialize-watermarks"
  description  = "Initialise PostgreSQL watermarks after verified full load"
  role_arn     = module.iam.glue_role_arn
  max_capacity = 0.0625
  max_retries  = 0
  timeout      = 5

  connections = [
    "${var.project_name}-postgresql-connection"
  ]

  command {
    name            = "pythonshell"
    python_version  = "3.9"
    script_location = "s3://${module.s3.bucket_name}/${aws_s3_object.watermark_script.key}"
  }

  default_arguments = {
    "--job-language"   = "python"
    "--library-set"    = "none"
    "--extra-py-files" = "s3://${module.s3.bucket_name}/${aws_s3_object.watermark_psycopg2_wheel.key}"
    "--bucket"         = module.s3.bucket_name
    "--secret_arn"     = module.secrets_manager.secret_arn
    "--ca_key"         = aws_s3_object.rds_ca_certificate.key
    "--TempDir"        = "s3://${module.s3.bucket_name}/temp/bronze/"
  }

  execution_property {
    max_concurrent_runs = 1
  }

  depends_on = [
    module.iam,
    module.glue_connection,
    aws_vpc_endpoint.secretsmanager,
    aws_vpc_security_group_ingress_rule.secrets_from_glue
  ]
}

