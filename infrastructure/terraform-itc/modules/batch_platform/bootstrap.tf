locals {
  bootstrap_sql = toset(["01_create_dimension_tables.sql", "02_create_fact_tables.sql",
    "03_load_dimension_tables.sql", "04_load_fact_tables.sql", "06_create_timestamp_triggers.sql",
  "08_create_watermark_table.sql", "09_create_incremental_indexes.sql"])
}
resource "aws_s3_object" "bootstrap_sql" {
  for_each    = var.enable_source_bootstrap ? local.bootstrap_sql : toset([])
  bucket      = module.s3.bucket_name
  key         = "bootstrap/sql/${each.value}"
  source      = "${path.root}/../../sql/${each.value}"
  source_hash = filemd5("${path.root}/../../sql/${each.value}")
}
resource "aws_s3_object" "bootstrap_script" {
  count       = var.enable_source_bootstrap ? 1 : 0
  bucket      = module.s3.bucket_name
  key         = "scripts/bootstrap/initialize_source.py"
  source      = "${path.root}/../../src/bootstrap/initialize_source.py"
  source_hash = filemd5("${path.root}/../../src/bootstrap/initialize_source.py")
}
resource "aws_iam_role" "bootstrap" {
  count = var.enable_source_bootstrap ? 1 : 0
  name  = "AWSGlueServiceRole-${var.project_name}-source-bootstrap"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "sts:AssumeRole", Principal = { Service = "glue.amazonaws.com" } }]
  })
}
resource "aws_glue_connection" "bootstrap_network" {
  count                 = var.enable_source_bootstrap ? 1 : 0
  name                  = "${var.project_name}-bootstrap-network"
  connection_type       = "NETWORK"
  connection_properties = {}
  physical_connection_requirements {
    availability_zone      = module.vpc.availability_zones[0]
    subnet_id              = module.vpc.private_subnet_ids[0]
    security_group_id_list = [module.glue_network.glue_security_group_id]
  }
}
resource "aws_iam_role_policy" "bootstrap" {
  count = var.enable_source_bootstrap ? 1 : 0
  role  = aws_iam_role.bootstrap[0].name
  name  = "${var.project_name}-source-bootstrap"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"], Resource = module.rds.db_master_secret_arn },
      { Effect = "Allow", Action = ["secretsmanager:PutSecretValue"], Resource = module.secrets_manager.secret_arn },
      { Effect = "Allow", Action = ["s3:ListBucket", "s3:GetBucketLocation"], Resource = module.s3.bucket_arn },
      { Effect = "Allow", Action = ["s3:GetObject"], Resource = ["${module.s3.bucket_arn}/bootstrap/*", "${module.s3.bucket_arn}/scripts/bootstrap/*", aws_s3_object.rds_ca_certificate.arn, aws_s3_object.watermark_psycopg2_wheel.arn, "${module.s3.bucket_arn}/temp/bootstrap/*"] },
      { Effect = "Allow", Action = ["s3:PutObject", "s3:DeleteObject", "s3:AbortMultipartUpload"], Resource = "${module.s3.bucket_arn}/temp/bootstrap/*" },
      { Effect = "Allow", Action = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"], Resource = "arn:aws:logs:${var.region}:${data.aws_caller_identity.current.account_id}:log-group:/aws-glue/*" },
      { Effect = "Allow", Action = ["ec2:DescribeVpcEndpoints", "ec2:DescribeRouteTables", "ec2:DescribeNetworkInterfaces", "ec2:DescribeSecurityGroups", "ec2:DescribeSubnets", "ec2:DescribeVpcAttribute", "ec2:DescribeVpcs", "ec2:CreateNetworkInterface", "ec2:DeleteNetworkInterface"], Resource = "*" },
      { Effect = "Allow", Action = ["ec2:CreateTags", "ec2:DeleteTags"], Resource = "arn:aws:ec2:${var.region}:${data.aws_caller_identity.current.account_id}:network-interface/*", Condition = { "ForAllValues:StringEquals" = { "aws:TagKeys" = ["aws-glue-service-resource"] } } },
      { Effect = "Allow", Action = ["glue:GetConnection"], Resource = ["arn:aws:glue:${var.region}:${data.aws_caller_identity.current.account_id}:catalog", "arn:aws:glue:${var.region}:${data.aws_caller_identity.current.account_id}:connection/${aws_glue_connection.bootstrap_network[0].name}"] }
    ]
  })
}
resource "aws_glue_job" "bootstrap" {
  count        = var.enable_source_bootstrap ? 1 : 0
  name         = "${var.project_name}-initialize-source"
  role_arn     = aws_iam_role.bootstrap[0].arn
  max_capacity = 0.0625
  max_retries  = 0
  timeout      = 20
  connections  = [aws_glue_connection.bootstrap_network[0].name]
  command {
    name            = "pythonshell"
    python_version  = "3.9"
    script_location = "s3://${module.s3.bucket_name}/${aws_s3_object.bootstrap_script[0].key}"
  }
  default_arguments = {
    "--job-language"   = "python"
    "--library-set"    = "none"
    "--extra-py-files" = "s3://${module.s3.bucket_name}/${aws_s3_object.watermark_psycopg2_wheel.key}"
    "--bucket"         = module.s3.bucket_name
    "--admin_secret"   = module.rds.db_master_secret_arn
    "--glue_secret"    = module.secrets_manager.secret_arn
    "--host"           = module.rds.db_address
    "--port"           = tostring(module.rds.db_port)
    "--database"       = module.rds.db_name
    "--ca_key"         = aws_s3_object.rds_ca_certificate.key
    "--TempDir"        = "s3://${module.s3.bucket_name}/temp/bootstrap/"
  }
  execution_property { max_concurrent_runs = 1 }
  depends_on = [aws_s3_object.bootstrap_sql, aws_iam_role_policy.bootstrap, aws_vpc_endpoint.secretsmanager, aws_vpc_security_group_ingress_rule.secrets_from_glue, module.glue_network]
}
