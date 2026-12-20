output "vault_name" {
  description = "Vault in the home region."
  value       = aws_backup_vault.this.name
}

output "copy_vault_arn" {
  description = "Vault in copy_region, or null when copies are off."
  value       = try(aws_backup_vault.copy[0].arn, null)
}

output "plan_id" {
  description = "Backup plan ID."
  value       = aws_backup_plan.this.id
}

output "role_arn" {
  description = "Role AWS Backup uses for backup and restore jobs, also usable for on-demand restores in a drill."
  value       = aws_iam_role.backup.arn
}
