variable "aws_region" {
  description = "Primary AWS region"
  type        = string
  default     = "eu-central-1"
}

variable "project_name" {
  description = "Project identifier"
  type        = string
  default     = "aws-rds-backup-disaster-recovery"
}

variable "resource_prefix" {
  description = "Prefix for AWS resource names"
  type        = string
  default     = "rds-backup-dr"
}

variable "environment" {
  description = "Deployment environment"
  type        = string
  default     = "learning"
}
