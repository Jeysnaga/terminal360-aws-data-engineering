variable "project_name" { type = string }
variable "vpc_id" { type = string }
variable "subnet_ids" { type = list(string) }
variable "redshift_security_group_id" { type = string }
variable "redshift_address" { type = string }
variable "redshift_database" { type = string }
variable "secret_arn" { type = string }
variable "principal_arn" { type = string }

resource "aws_security_group" "quicksight" {
  name        = "${var.project_name}-quicksight"
  description = "Private QuickSight warehouse access"
  vpc_id      = var.vpc_id
}
resource "aws_vpc_security_group_egress_rule" "redshift" {
  security_group_id            = aws_security_group.quicksight.id
  referenced_security_group_id = var.redshift_security_group_id
  ip_protocol                  = "tcp"
  from_port                    = 5439
  to_port                      = 5439
}
resource "aws_vpc_security_group_ingress_rule" "redshift" {
  security_group_id            = var.redshift_security_group_id
  referenced_security_group_id = aws_security_group.quicksight.id
  ip_protocol                  = "tcp"
  from_port                    = 5439
  to_port                      = 5439
}
resource "aws_iam_role" "network" {
  name = "${var.project_name}-quicksight-vpc"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "sts:AssumeRole", Principal = { Service = "quicksight.amazonaws.com" } }]
  })
}
resource "aws_iam_role_policy" "network" {
  role = aws_iam_role.network.name
  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = ["ec2:DescribeSecurityGroups", "ec2:DescribeSubnets", "ec2:CreateNetworkInterface", "ec2:DeleteNetworkInterface", "ec2:ModifyNetworkInterfaceAttribute"], Resource = "*" }]
  })
}
resource "aws_quicksight_vpc_connection" "warehouse" {
  vpc_connection_id  = "${var.project_name}-warehouse"
  name               = "Terminal360 ITC warehouse"
  role_arn           = aws_iam_role.network.arn
  security_group_ids = [aws_security_group.quicksight.id]
  subnet_ids         = var.subnet_ids
  depends_on         = [aws_iam_role_policy.network, aws_vpc_security_group_ingress_rule.redshift, aws_vpc_security_group_egress_rule.redshift]
}
resource "aws_quicksight_data_source" "warehouse" {
  data_source_id = "${var.project_name}-redshift"
  name           = "Terminal360 ITC Redshift"
  type           = "REDSHIFT"
  parameters {
    redshift {
      host     = var.redshift_address
      port     = 5439
      database = var.redshift_database
    }
  }
  credentials { secret_arn = var.secret_arn }
  vpc_connection_properties { vpc_connection_arn = aws_quicksight_vpc_connection.warehouse.arn }
  ssl_properties { disable_ssl = false }
  permission {
    principal = var.principal_arn
    actions   = ["quicksight:DescribeDataSource", "quicksight:DescribeDataSourcePermissions", "quicksight:PassDataSource", "quicksight:UpdateDataSource", "quicksight:DeleteDataSource", "quicksight:UpdateDataSourcePermissions"]
  }
  lifecycle {
    precondition {
      condition     = var.secret_arn != null && var.principal_arn != null
      error_message = "Create the read-only reporting secret and QuickSight principal first."
    }
  }
}
output "data_source_arn" { value = aws_quicksight_data_source.warehouse.arn }
resource "aws_quicksight_data_set" "gold" {
  for_each    = jsondecode(file("${path.module}/tables.json"))
  data_set_id = "${var.project_name}-${replace(each.key, "_", "-")}"
  name        = each.key
  import_mode = "DIRECT_QUERY"
  physical_table_map {
    physical_table_map_id = "physical"
    relational_table {
      data_source_arn = aws_quicksight_data_source.warehouse.arn
      schema          = "gold"
      name            = each.key
      dynamic "input_columns" {
        for_each = each.value
        content {
          name = input_columns.key
          type = input_columns.value
        }
      }
    }
  }
  logical_table_map {
    logical_table_map_id = "logical"
    alias                = each.key
    source { physical_table_id = "physical" }
  }
  permissions {
    principal = var.principal_arn
    actions   = ["quicksight:DescribeDataSet", "quicksight:DescribeDataSetPermissions", "quicksight:PassDataSet", "quicksight:DescribeIngestion", "quicksight:ListIngestions", "quicksight:UpdateDataSet", "quicksight:DeleteDataSet", "quicksight:CreateIngestion", "quicksight:CancelIngestion", "quicksight:UpdateDataSetPermissions"]
  }
}
