resource "aws_cloudwatch_log_group" "postgresql" {
  name              = "/aws/rds/instance/${var.resource_prefix}-source/postgresql"
  retention_in_days = 1

  tags = {
    Name = "${var.resource_prefix}-postgresql-logs"
  }
}
