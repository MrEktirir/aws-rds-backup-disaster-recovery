resource "aws_security_group" "runner" {
  name        = "${var.resource_prefix}-runner-sg"
  description = "Security group for the SSM EC2 runner"
  vpc_id      = aws_vpc.main.id

  tags = {
    Name = "${var.resource_prefix}-runner-sg"
  }
}

resource "aws_security_group" "database" {
  name        = "${var.resource_prefix}-database-sg"
  description = "Security group for source and restored databases"
  vpc_id      = aws_vpc.main.id

  tags = {
    Name = "${var.resource_prefix}-database-sg"
  }
}

resource "aws_vpc_security_group_egress_rule" "runner_https" {
  security_group_id = aws_security_group.runner.id
  description       = "HTTPS for SSM and AWS APIs"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}

resource "aws_vpc_security_group_egress_rule" "runner_postgres" {
  security_group_id            = aws_security_group.runner.id
  referenced_security_group_id = aws_security_group.database.id
  description                  = "PostgreSQL access to RDS"
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}

resource "aws_vpc_security_group_ingress_rule" "database_postgres" {
  security_group_id            = aws_security_group.database.id
  referenced_security_group_id = aws_security_group.runner.id
  description                  = "PostgreSQL access from EC2 runner"
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}
