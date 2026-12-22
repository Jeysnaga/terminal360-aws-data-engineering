resource "aws_s3_object" "diagnostic_script" {
  bucket      = var.bucket_name
  key         = "scripts/diagnostics/glue_diagnostic.py"
  source      = var.script_path
  source_hash = filemd5(var.script_path)
}

resource "aws_glue_job" "diagnostic" {
  name         = "${var.project_name}-glue-diagnostic"
  description  = "Diagnostic job for AWS runtime permissions"
  role_arn     = var.glue_role_arn
  connections  = var.connection_name == null ? [] : [var.connection_name]
  max_capacity = 0.0625
  max_retries  = 0
  timeout      = 5

  command {
    name            = "pythonshell"
    python_version  = "3.9"
    script_location = "s3://${var.bucket_name}/${aws_s3_object.diagnostic_script.key}"
  }

  default_arguments = {
    "--job-language" = "python"
    "--library-set"  = "analytics"
    "--region"       = var.region
    "--bucket"       = var.bucket_name
    "--connection"   = var.diagnostic_connection_name
    "--secret"       = var.secret_arn
  }

  execution_property {
    max_concurrent_runs = 1
  }

  tags = {
    Name = "${var.project_name}-glue-diagnostic"
  }
}



