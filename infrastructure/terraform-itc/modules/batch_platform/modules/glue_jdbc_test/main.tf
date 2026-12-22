resource "aws_s3_object" "jdbc_script" {
  bucket      = var.bucket_name
  key         = "scripts/diagnostics/glue_jdbc_test.py"
  source      = var.script_path
  source_hash = filemd5(var.script_path)
}

resource "aws_glue_job" "jdbc_test" {
  name              = "${var.project_name}-glue-jdbc-test"
  description       = "Private PostgreSQL JDBC connectivity test"
  role_arn          = var.glue_role_arn
  glue_version      = "5.0"
  worker_type       = "G.1X"
  number_of_workers = 2
  connections       = [var.connection_name]
  max_retries       = 0
  timeout           = 5

  command {
    name            = "glueetl"
    python_version  = "3"
    script_location = "s3://${var.bucket_name}/${aws_s3_object.jdbc_script.key}"
  }

  default_arguments = {
    "--job-language"    = "python"
    "--connection_name" = var.connection_name
  }

  execution_property {
    max_concurrent_runs = 1
  }
}
