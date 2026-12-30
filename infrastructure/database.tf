resource "aws_db_subnet_group" "main" {
  name = "${var.resource_prefix}-subnet-group"

  subnet_ids = [
    aws_subnet.private_a.id,
    aws_subnet.private_b.id
  ]

  tags = {
    Name = "${var.resource_prefix}-subnet-group"
  }
}

resource "aws_db_parameter_group" "main" {
  name   = "${var.resource_prefix}-postgres16"
  family = "postgres16"

  parameter {
    name         = "rds.force_ssl"
    value        = "1"
    apply_method = "pending-reboot"
  }

  tags = {
    Name = "${var.resource_prefix}-postgres16"
  }
}

resource "aws_db_instance" "source" {
  depends_on = [aws_cloudwatch_log_group.postgresql]

  identifier = "${var.resource_prefix}-source"

  engine               = "postgres"
  engine_version       = "16.16"
  instance_class       = "db.t4g.small"
  parameter_group_name = aws_db_parameter_group.main.name

  allocated_storage     = 20
  max_allocated_storage = 0
  storage_type          = "gp3"
  storage_encrypted     = true

  db_name  = "omdrs"
  username = "dbadmin"

  manage_master_user_password = true

  port                   = 5432
  publicly_accessible    = false
  multi_az               = false
  db_subnet_group_name   = aws_db_subnet_group.main.name
  vpc_security_group_ids = [aws_security_group.database.id]

  backup_retention_period = 7
  backup_window           = "02:00-02:30"
  maintenance_window      = "sun:03:00-sun:03:30"

  copy_tags_to_snapshot      = true
  auto_minor_version_upgrade = false
  apply_immediately          = true

  enabled_cloudwatch_logs_exports = ["postgresql"]

  deletion_protection      = false
  skip_final_snapshot      = true
  delete_automated_backups = true

  tags = {
    Name = "${var.resource_prefix}-source"
    Role = "source-database"
  }
}
