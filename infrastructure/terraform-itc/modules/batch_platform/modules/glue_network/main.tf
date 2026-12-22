# Glue Security Group
resource "aws_security_group" "glue" {
  name        = "${var.project_name}-glue-sg"
  description = "Security group for Terminal360 Glue ETL"
  vpc_id      = var.vpc_id

  tags = {
    Name = "${var.project_name}-glue-sg"
  }
}

# Allow communication between Glue Spark workers
resource "aws_vpc_security_group_ingress_rule" "glue_self" {
  security_group_id            = aws_security_group.glue.id
  referenced_security_group_id = aws_security_group.glue.id
  description                  = "Internal Glue Spark communication"
  from_port                    = 0
  to_port                      = 65535
  ip_protocol                  = "tcp"
}

# Allow outbound communication
resource "aws_vpc_security_group_egress_rule" "glue_outbound" {
  security_group_id = aws_security_group.glue.id
  description       = "Allow Glue outbound communication"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

# Allow Glue to connect to PostgreSQL
resource "aws_vpc_security_group_ingress_rule" "rds_from_glue" {
  security_group_id            = var.rds_security_group_id
  referenced_security_group_id = aws_security_group.glue.id
  description                  = "Allow PostgreSQL access from Glue"
  from_port                    = 5432
  to_port                      = 5432
  ip_protocol                  = "tcp"
}
