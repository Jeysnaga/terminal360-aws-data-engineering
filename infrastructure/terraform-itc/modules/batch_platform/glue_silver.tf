resource "aws_s3_object" "silver_script" {
  bucket      = module.s3.bucket_name
  key         = "scripts/silver/bronze_to_silver.py"
  source      = "${path.root}/../../src/silver/bronze_to_silver.py"
  source_hash = filemd5("${path.root}/../../src/silver/bronze_to_silver.py")
}

resource "aws_iam_role_policy" "silver_write_support" {
  name = "${var.project_name}-silver-write-policy"
  role = module.iam.glue_role_name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "s3:GetObject",
        "s3:PutObject",
        "s3:DeleteObject",
        "s3:AbortMultipartUpload",
        "s3:ListMultipartUploadParts"
      ]
      Resource = [
        "${module.s3.bucket_arn}/silver/*",
        "${module.s3.bucket_arn}/quarantine/silver/*",
        "${module.s3.bucket_arn}/audit/silver/*",
        "${module.s3.bucket_arn}/temp/silver/*"
      ]
    }]
  })
}

resource "aws_glue_job" "silver_transformation" {
  name              = "${var.project_name}-bronze-to-silver"
  description       = "Validated and deduplicated Silver snapshots"
  role_arn          = module.iam.glue_role_arn
  glue_version      = "5.0"
  worker_type       = "G.1X"
  number_of_workers = 2
  timeout           = 15
  max_retries       = 0

  command {
    name            = "glueetl"
    python_version  = "3"
    script_location = "s3://${module.s3.bucket_name}/${aws_s3_object.silver_script.key}"
  }

  default_arguments = {
    "--job-language"        = "python"
    "--job-bookmark-option" = "job-bookmark-disable"
    "--bucket"              = module.s3.bucket_name
    "--TempDir"             = "s3://${module.s3.bucket_name}/temp/silver/"
  }

  execution_property {
    max_concurrent_runs = 1
  }

  depends_on = [
    aws_iam_role_policy.silver_write_support
  ]
}
