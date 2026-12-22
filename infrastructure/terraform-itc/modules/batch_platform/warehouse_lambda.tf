locals {
  warehouse_manifest_function_name = "${var.project_name}-prepare-redshift-load"

  warehouse_gold_tables = [
    "gold_monthly_movements",
    "gold_monthly_reported_throughput",
    "gold_monthly_finance",
    "gold_monthly_energy",
    "gold_monthly_occupancy"
  ]
}

data "archive_file" "warehouse_manifest" {
  type        = "zip"
  source_file = "${path.root}/../../src/warehouse/prepare_redshift_load.py"
  output_path = "${path.root}/.terraform/prepare_redshift_load.zip"
}

resource "aws_iam_role" "warehouse_manifest" {
  name = "${var.project_name}-warehouse-manifest-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = {
        Service = "lambda.amazonaws.com"
      }
      Action = "sts:AssumeRole"
    }]
  })
}

resource "aws_cloudwatch_log_group" "warehouse_manifest" {
  name              = "/aws/lambda/${local.warehouse_manifest_function_name}"
  retention_in_days = 7
}

resource "aws_iam_role_policy" "warehouse_manifest" {
  name = "${var.project_name}-warehouse-manifest-policy"
  role = aws_iam_role.warehouse_manifest.name

  policy = jsonencode({
    Version = "2012-10-17"

    Statement = [
      {
        Sid    = "ReadGoldAuditManifests"
        Effect = "Allow"
        Action = ["s3:GetObject"]

        Resource = [
          "${module.s3.bucket_arn}/audit/gold/latest.json",
          "${module.s3.bucket_arn}/audit/gold/run_id=*/manifest.json"
        ]
      },
      {
        Sid      = "ListGoldParquetFiles"
        Effect   = "Allow"
        Action   = ["s3:ListBucket"]
        Resource = module.s3.bucket_arn

        Condition = {
          StringLike = {
            "s3:prefix" = [
              for table in local.warehouse_gold_tables :
              "gold/${table}/run_id=*/"
            ]
          }
        }
      },
      {
        Sid      = "WriteRedshiftCopyManifests"
        Effect   = "Allow"
        Action   = ["s3:PutObject"]
        Resource = "${module.s3.bucket_arn}/gold/_redshift_manifests/automated/*"
      },
      {
        Sid    = "WriteCloudWatchLogs"
        Effect = "Allow"

        Action = [
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]

        Resource = "${aws_cloudwatch_log_group.warehouse_manifest.arn}:*"
      }
    ]
  })
}

resource "aws_lambda_function" "warehouse_manifest" {
  function_name = local.warehouse_manifest_function_name
  description   = "Prepare Redshift COPY manifests from successful Gold datasets"

  role    = aws_iam_role.warehouse_manifest.arn
  runtime = "python3.12"
  handler = "prepare_redshift_load.lambda_handler"

  filename         = data.archive_file.warehouse_manifest.output_path
  source_code_hash = data.archive_file.warehouse_manifest.output_base64sha256

  memory_size = 128
  timeout     = 60

  environment {
    variables = {
      BUCKET_NAME = module.s3.bucket_name
    }
  }

  depends_on = [
    aws_iam_role_policy.warehouse_manifest,
    aws_cloudwatch_log_group.warehouse_manifest
  ]
}
