output "arn" {
  description = "Instance ARN, for AWS Backup selections."
  value       = aws_db_instance.this.arn
}

output "address" {
  description = "Hostname of the instance (follows the primary on Multi-AZ failover)."
  value       = aws_db_instance.this.address
}

output "port" {
  description = "PostgreSQL port."
  value       = aws_db_instance.this.port
}

output "database_name" {
  description = "Name of the initial database."
  value       = aws_db_instance.this.db_name
}

output "master_user_secret_arn" {
  description = "ARN of the RDS-managed Secrets Manager secret holding username and password."
  value       = aws_db_instance.this.master_user_secret[0].secret_arn
}

output "kms_key_arn" {
  description = "KMS key encrypting storage and the master secret; readers of the secret need kms:Decrypt on it."
  value       = aws_kms_key.db.arn
}

output "security_group_id" {
  description = "Security group attached to the instance."
  value       = aws_security_group.db.id
}

output "backup_replica_arn" {
  description = "ARN of the replicated automated backups in the replica region, or null."
  value       = try(aws_db_instance_automated_backups_replication.this[0].id, null)
}
