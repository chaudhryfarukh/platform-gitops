variable "name" {
  description = "Identifier for the instance and its supporting resources."
  type        = string
}

variable "vpc_id" {
  description = "VPC for the database security group."
  type        = string
}

variable "subnet_ids" {
  description = "Isolated database subnets, one per AZ."
  type        = list(string)
}

variable "allowed_security_groups" {
  description = "Security groups allowed to connect on 5432, keyed by a static label (the IDs are usually unknown until apply)."
  type        = map(string)
}

variable "engine_version" {
  description = "PostgreSQL major version. Minor versions are applied by RDS in the maintenance window."
  type        = string
  default     = "16"
}

variable "instance_class" {
  description = "RDS instance class."
  type        = string
}

variable "allocated_storage_gb" {
  description = "Initial gp3 storage."
  type        = number
  default     = 50
}

variable "max_allocated_storage_gb" {
  description = "Upper bound for storage autoscaling."
  type        = number
  default     = 200
}

variable "multi_az" {
  description = "Synchronous standby in a second AZ with automatic failover."
  type        = bool
}

variable "database_name" {
  description = "Database created at launch."
  type        = string
  default     = "ledgerflow"
}

variable "master_username" {
  description = "Master user name. The password is generated and rotated by RDS in Secrets Manager."
  type        = string
  default     = "ledgerflow"
}

variable "backup_retention_days" {
  description = "Automated backup (PITR) retention."
  type        = number
  default     = 14

  validation {
    condition     = var.backup_retention_days >= 1 && var.backup_retention_days <= 35
    error_message = "RDS supports 1 to 35 days of automated backups."
  }
}

variable "backup_replica_region" {
  description = "Region to replicate automated backups to for cross-region point-in-time recovery. null turns replication off."
  type        = string
  default     = null
}

variable "backup_replica_retention_days" {
  description = "Retention of the replicated automated backups. null uses backup_retention_days."
  type        = number
  default     = null

  validation {
    condition     = var.backup_replica_retention_days == null ? true : (var.backup_replica_retention_days >= 1 && var.backup_replica_retention_days <= 35)
    error_message = "Replicated automated backups keep 1 to 35 days."
  }
}

variable "deletion_protection" {
  description = "Block deletion at the API level."
  type        = bool
  default     = true
}

variable "apply_immediately" {
  description = "Apply modifications now instead of in the maintenance window."
  type        = bool
  default     = false
}

variable "log_retention_days" {
  description = "Retention for exported PostgreSQL logs."
  type        = number
  default     = 365
}

variable "tags" {
  description = "Extra tags for resources in this module."
  type        = map(string)
  default     = {}
}
