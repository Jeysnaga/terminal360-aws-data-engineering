resource "aws_secretsmanager_secret" "postgresql" {
  name                    = "${var.project_name}/${var.secret_suffix}"
  description             = "Terminal360 PostgreSQL database credentials"
  recovery_window_in_days = 7
}
