resource "aws_iam_role" "redshift" {
  name = "${var.project_name}-redshift-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = {
        Service = [
          "redshift.amazonaws.com",
          "redshift-serverless.amazonaws.com"
        ]
      }
      Action = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "redshift_gold_access" {
  name = "${var.project_name}-redshift-gold-policy"
  role = aws_iam_role.redshift.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:GetBucketLocation"]
        Resource = module.s3.bucket_arn
      },
      {
        Effect   = "Allow"
        Action   = ["s3:ListBucket"]
        Resource = module.s3.bucket_arn

        Condition = {
          StringLike = {
            "s3:prefix" = ["gold", "gold/*"]
          }
        }
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject"]
        Resource = "${module.s3.bucket_arn}/gold/*"
      }
    ]
  })
}

resource "aws_security_group" "redshift" {
  name        = "${var.project_name}-redshift-sg"
  description = "Private Redshift Serverless warehouse"
  vpc_id      = module.vpc.vpc_id
}

resource "aws_redshiftserverless_namespace" "terminal360" {
  namespace_name = "${var.project_name}-warehouse"
  db_name        = "terminal360_dw"

  admin_username        = "terminal360_dw_admin"
  manage_admin_password = true

  iam_roles            = [aws_iam_role.redshift.arn]
  default_iam_role_arn = aws_iam_role.redshift.arn

  depends_on = [
    aws_iam_role_policy.redshift_gold_access
  ]
}

resource "aws_redshiftserverless_workgroup" "terminal360" {
  workgroup_name = "${var.project_name}-warehouse-wg"
  namespace_name = aws_redshiftserverless_namespace.terminal360.namespace_name

  base_capacity = 4
  max_capacity  = 4

  publicly_accessible  = true
  enhanced_vpc_routing = false

  subnet_ids = [
    for subnet in aws_subnet.redshift_public : subnet.id
  ]

  security_group_ids = [aws_security_group.redshift.id]

  depends_on = [
    aws_route_table_association.redshift_public,
    aws_vpc_security_group_ingress_rule.powerbi_access
  ]
}

resource "aws_redshiftserverless_usage_limit" "monthly_compute" {
  resource_arn  = aws_redshiftserverless_workgroup.terminal360.arn
  usage_type    = "serverless-compute"
  amount        = var.redshift_monthly_rpu_hours
  period        = "monthly"
  breach_action = "deactivate"
}

output "redshift_workgroup_name" {
  value = aws_redshiftserverless_workgroup.terminal360.workgroup_name
}

output "redshift_database_name" {
  value = aws_redshiftserverless_namespace.terminal360.db_name
}

resource "aws_route" "powerbi_restricted_access" {
  route_table_id         = module.vpc.private_route_table_id
  destination_cidr_block = "109.146.112.138/32"
  gateway_id             = aws_internet_gateway.redshift_public.id
}