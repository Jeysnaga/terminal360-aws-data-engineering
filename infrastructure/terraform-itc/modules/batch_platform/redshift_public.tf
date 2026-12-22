resource "aws_internet_gateway" "redshift_public" {
  vpc_id = module.vpc.vpc_id

  tags = {
    Name = "${var.project_name}-redshift-igw"
  }
}

resource "aws_subnet" "redshift_public" {
  for_each = {
    "eu-west-2a" = "10.0.101.0/24"
    "eu-west-2b" = "10.0.102.0/24"
  }

  vpc_id                  = module.vpc.vpc_id
  availability_zone       = each.key
  cidr_block              = each.value
  map_public_ip_on_launch = false

  tags = {
    Name = "${var.project_name}-redshift-public-${each.key}"
  }
}

resource "aws_route_table" "redshift_public" {
  vpc_id = module.vpc.vpc_id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.redshift_public.id
  }

  tags = {
    Name = "${var.project_name}-redshift-public-rt"
  }
}

resource "aws_route_table_association" "redshift_public" {
  for_each = aws_subnet.redshift_public

  subnet_id      = each.value.id
  route_table_id = aws_route_table.redshift_public.id
}

resource "aws_vpc_security_group_ingress_rule" "powerbi_access" {
  security_group_id = aws_security_group.redshift.id

  description = "Restricted Power BI Desktop access"
  cidr_ipv4   = "109.146.112.138/32"
  ip_protocol = "tcp"
  from_port   = 5439
  to_port     = 5439
}
