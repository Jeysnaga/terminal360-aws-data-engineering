resource "aws_iam_role_policy" "bronze_write_support" {
  name = "${var.project_name}-bronze-write-policy"
  role = module.iam.glue_role_name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:ListBucketMultipartUploads"]
        Resource = module.s3.bucket_arn
      },
      {
        Effect = "Allow"
        Action = [
          "s3:DeleteObject",
          "s3:ListMultipartUploadParts"
        ]
        Resource = [
          "${module.s3.bucket_arn}/bronze/terminal360_*/*",
          "${module.s3.bucket_arn}/temp/bronze/*"
        ]
      }
    ]
  })
}

resource "aws_s3_object" "bronze_script" {
  bucket      = module.s3.bucket_name
  key         = "scripts/bronze/postgres_to_bronze.py"
  source      = "${path.root}/../../src/bronze/postgres_to_bronze.py"
  source_hash = filemd5("${path.root}/../../src/bronze/postgres_to_bronze.py")
}

resource "aws_glue_job" "bronze_ingestion" {
  name              = "${var.project_name}-postgres-to-bronze"
  description       = "Terminal360 PostgreSQL to Bronze ingestion"
  role_arn          = module.iam.glue_role_arn
  glue_version      = "5.0"
  worker_type       = "G.1X"
  number_of_workers = 2
  max_retries       = 0
  timeout           = 15

  connections = [
    "${var.project_name}-postgresql-connection"
  ]

  command {
    name            = "glueetl"
    python_version  = "3"
    script_location = "s3://${module.s3.bucket_name}/${aws_s3_object.bronze_script.key}"
  }

  default_arguments = {
    "--job-language"                          = "python"
    "--bucket"                                = module.s3.bucket_name
    "--connection_name"                       = "${var.project_name}-postgresql-connection"
    "--TempDir"                               = "s3://${module.s3.bucket_name}/temp/bronze/"
    "--job-bookmark-option"                   = "job-bookmark-disable"
    "--enable-s3-parquet-optimized-committer" = "true"
  }

  execution_property {
    max_concurrent_runs = 1
  }

  depends_on = [
    module.glue_connection,
    module.iam,
    aws_iam_role_policy.bronze_write_support,
    aws_vpc_endpoint.secretsmanager,
    aws_vpc_security_group_ingress_rule.secrets_from_glue
  ]
}
