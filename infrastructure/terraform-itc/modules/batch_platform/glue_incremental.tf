locals {
  spark_psycopg2_wheel = "psycopg2_binary-2.9.10-cp311-cp311-manylinux_2_17_x86_64.manylinux2014_x86_64.whl"
}

resource "aws_s3_object" "spark_psycopg2_wheel" {
  bucket      = module.s3.bucket_name
  key         = "scripts/dependencies/${local.spark_psycopg2_wheel}"
  source      = "${path.root}/../../vendor/wheels/${local.spark_psycopg2_wheel}"
  source_hash = filemd5("${path.root}/../../vendor/wheels/${local.spark_psycopg2_wheel}")
}

resource "aws_s3_object" "incremental_script" {
  bucket      = module.s3.bucket_name
  key         = "scripts/bronze/postgres_incremental_to_bronze.py"
  source      = "${path.root}/../../src/bronze/postgres_incremental_to_bronze.py"
  source_hash = filemd5("${path.root}/../../src/bronze/postgres_incremental_to_bronze.py")
}

resource "aws_glue_job" "incremental_ingestion" {
  name              = "${var.project_name}-postgres-incremental-to-bronze"
  role_arn          = module.iam.glue_role_arn
  glue_version      = "5.0"
  worker_type       = "G.1X"
  number_of_workers = 2
  max_retries       = 0
  timeout           = 15

  connections = ["${var.project_name}-postgresql-connection"]

  command {
    name            = "glueetl"
    python_version  = "3"
    script_location = "s3://${module.s3.bucket_name}/${aws_s3_object.incremental_script.key}"
  }

  default_arguments = {
    "--job-language"                          = "python"
    "--bucket"                                = module.s3.bucket_name
    "--connection_name"                       = "${var.project_name}-postgresql-connection"
    "--secret_arn"                            = module.secrets_manager.secret_arn
    "--ca_key"                                = aws_s3_object.rds_ca_certificate.key
    "--TempDir"                               = "s3://${module.s3.bucket_name}/temp/bronze/"
    "--job-bookmark-option"                   = "job-bookmark-disable"
    "--enable-s3-parquet-optimized-committer" = "true"
    "--additional-python-modules"             = "s3://${module.s3.bucket_name}/${aws_s3_object.spark_psycopg2_wheel.key}"
    "--python-modules-installer-option"       = "--no-index --no-deps"
    "--lookback_seconds"                      = "300"
  }

  execution_property {
    max_concurrent_runs = 1
  }

  depends_on = [
    module.iam,
    module.glue_connection,
    aws_iam_role_policy.bronze_write_support,
    aws_vpc_endpoint.secretsmanager,
    aws_vpc_security_group_ingress_rule.secrets_from_glue
  ]
}
