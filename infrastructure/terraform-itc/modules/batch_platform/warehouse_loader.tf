locals {
  warehouse_loader_function_name = "${var.project_name}-warehouse-loader"
}

data "archive_file" "warehouse_loader" {
  type        = "zip"
  source_file = "${path.root}/../../src/warehouse/redshift_loader.py"
  output_path = "${path.root}/.terraform/redshift_loader.zip"
}

resource "aws_iam_role" "warehouse_loader" {
  name = "${var.project_name}-warehouse-loader-role"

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

resource "aws_cloudwatch_log_group" "warehouse_loader" {
  name              = "/aws/lambda/${local.warehouse_loader_function_name}"
  retention_in_days = 7
}

resource "aws_iam_role_policy" "warehouse_loader" {
  name = "${var.project_name}-warehouse-loader-policy"
  role = aws_iam_role.warehouse_loader.name

  policy = jsonencode({
    Version = "2012-10-17"

    Statement = [
      {
        Effect = "Allow"

        Action = [
          "redshift-data:ExecuteStatement",
          "redshift-data:BatchExecuteStatement",
          "redshift-serverless:GetCredentials"
        ]

        Resource = aws_redshiftserverless_workgroup.terminal360.arn
      },
      {
        Effect = "Allow"

        Action = [
          "redshift-data:DescribeStatement",
          "redshift-data:GetStatementResult",
          "redshift-data:CancelStatement"
        ]

        Resource = "*"
      },
      {
        Effect = "Allow"

        Action = [
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]

        Resource = "${aws_cloudwatch_log_group.warehouse_loader.arn}:*"
      }
    ]
  })
}

resource "aws_lambda_function" "warehouse_loader" {
  function_name = local.warehouse_loader_function_name
  description   = "Transactional Redshift loading and reconciliation"

  role    = aws_iam_role.warehouse_loader.arn
  runtime = "python3.12"
  handler = "redshift_loader.lambda_handler"

  filename         = data.archive_file.warehouse_loader.output_path
  source_code_hash = data.archive_file.warehouse_loader.output_base64sha256

  memory_size = 128
  timeout     = 60

  environment {
    variables = {
      WORKGROUP_NAME = aws_redshiftserverless_workgroup.terminal360.workgroup_name
      DATABASE_NAME  = aws_redshiftserverless_namespace.terminal360.db_name
      BUCKET_NAME    = module.s3.bucket_name
      COPY_ROLE_ARN  = aws_iam_role.redshift.arn
    }
  }

  depends_on = [
    aws_iam_role_policy.warehouse_loader,
    aws_cloudwatch_log_group.warehouse_loader
  ]
}
