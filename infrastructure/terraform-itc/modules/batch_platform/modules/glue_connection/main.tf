resource "aws_glue_connection" "postgresql" {
  name            = "${var.project_name}-postgresql-connection"
  description     = "Private JDBC connection to Terminal360 PostgreSQL"
  connection_type = "JDBC"

  connection_properties = {
    JDBC_CONNECTION_URL = "jdbc:postgresql://${var.db_endpoint}:${var.db_port}/${var.db_name}"
    SECRET_ID           = var.secret_arn
    JDBC_ENFORCE_SSL    = "true"
  }

  physical_connection_requirements {
    availability_zone      = var.availability_zone
    subnet_id              = var.subnet_id
    security_group_id_list = [var.security_group_id]
  }

  tags = {
    Name = "${var.project_name}-postgresql-connection"
  }
}
