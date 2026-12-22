resource "aws_security_group" "endpoints" {
  name        = "${var.project_name}-endpoints-sg"
  description = "Security group for Terminal360 VPC endpoints"
  vpc_id      = var.vpc_id

  tags = {
    Name = "${var.project_name}-endpoints-sg"
  }
}

resource "aws_vpc_security_group_ingress_rule" "https_from_glue" {
  security_group_id            = aws_security_group.endpoints.id
  referenced_security_group_id = var.glue_security_group_id

  description = "Allow HTTPS access from Terminal360 Glue"
  from_port   = 443
  to_port     = 443
  ip_protocol = "tcp"
}

resource "aws_vpc_endpoint" "glue" {
  vpc_id              = var.vpc_id
  service_name        = "com.amazonaws.${var.region}.glue"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = [var.subnet_id]
  security_group_ids  = [aws_security_group.endpoints.id]
  private_dns_enabled = var.private_dns_enabled

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = {
        AWS = var.glue_role_arn
      }
      Action = "glue:GetConnection"
      Resource = [
        var.connection_arn,
        split(":connection/", var.connection_arn)[0] == var.connection_arn ? var.connection_arn : "${split(":connection/", var.connection_arn)[0]}:catalog"
      ]
    }]
  })

  tags = {
    Name = "${var.project_name}-glue-endpoint"
  }
}

resource "aws_vpc_endpoint" "secrets_manager" {
  vpc_id              = var.vpc_id
  service_name        = "com.amazonaws.${var.region}.secretsmanager"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = [var.subnet_id]
  security_group_ids  = [aws_security_group.endpoints.id]
  private_dns_enabled = var.private_dns_enabled

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = {
        AWS = var.glue_role_arn
      }
      Action = [
        "secretsmanager:GetSecretValue",
        "secretsmanager:DescribeSecret"
      ]
      Resource = var.secret_arn
    }]
  })

  tags = {
    Name = "${var.project_name}-secretsmanager-endpoint"
  }
}
