resource "aws_security_group" "secrets_endpoint" {
  name        = "${var.project_name}-secrets-endpoint-sg"
  description = "Private Secrets Manager access for Glue"
  vpc_id      = module.vpc.vpc_id
}

resource "aws_vpc_security_group_ingress_rule" "secrets_from_glue" {
  security_group_id            = aws_security_group.secrets_endpoint.id
  referenced_security_group_id = module.glue_network.glue_security_group_id
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
}

resource "aws_vpc_endpoint" "secretsmanager" {
  vpc_id              = module.vpc.vpc_id
  service_name        = "com.amazonaws.${var.region}.secretsmanager"
  vpc_endpoint_type   = "Interface"
  private_dns_enabled = true

  subnet_ids         = [module.vpc.private_subnet_ids[0]]
  security_group_ids = [aws_security_group.secrets_endpoint.id]

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat([{
      Effect    = "Allow"
      Principal = "*"
      Action    = ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"]
      Resource  = module.secrets_manager.secret_arn
      }], var.enable_source_bootstrap ? [{
      Effect    = "Allow"
      Principal = "*"
      Action    = ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"]
      Resource  = module.rds.db_master_secret_arn
      Condition = { ArnEquals = { "aws:PrincipalArn" = aws_iam_role.bootstrap[0].arn } }
      }, {
      Effect    = "Allow"
      Principal = "*"
      Action    = ["secretsmanager:PutSecretValue"]
      Resource  = module.secrets_manager.secret_arn
      Condition = { ArnEquals = { "aws:PrincipalArn" = aws_iam_role.bootstrap[0].arn } }
    }] : [])
  })

  tags = {
    Name = "${var.project_name}-secrets-endpoint"
  }
}
