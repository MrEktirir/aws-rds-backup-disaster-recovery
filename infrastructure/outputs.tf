output "aws_region" {
  description = "Primary AWS region"
  value       = var.aws_region
}

output "vpc_id" {
  description = "Project VPC ID"
  value       = aws_vpc.main.id
}

output "runner_instance_id" {
  description = "EC2 runner instance ID"
  value       = aws_instance.runner.id
}

output "database_identifier" {
  description = "Source RDS instance identifier"
  value       = aws_db_instance.source.identifier
}

output "database_endpoint" {
  description = "Source PostgreSQL hostname"
  value       = aws_db_instance.source.address
}

output "database_port" {
  description = "PostgreSQL port"
  value       = aws_db_instance.source.port
}

output "database_name" {
  description = "Application database name"
  value       = aws_db_instance.source.db_name
}

output "database_subnet_group" {
  description = "DB subnet group for recovery instances"
  value       = aws_db_subnet_group.main.name
}

output "database_security_group_id" {
  description = "Security group for recovery instances"
  value       = aws_security_group.database.id
}

output "database_parameter_group" {
  description = "PostgreSQL parameter group"
  value       = aws_db_parameter_group.main.name
}

output "database_master_secret_arn" {
  description = "RDS-managed master secret ARN"
  value       = aws_db_instance.source.master_user_secret[0].secret_arn
  sensitive   = true
}

output "database_kms_key_id" {
  description = "Source database encryption key"
  value       = aws_db_instance.source.kms_key_id
}

output "backup_retention_period" {
  description = "Automated backup retention in days"
  value       = aws_db_instance.source.backup_retention_period
}
