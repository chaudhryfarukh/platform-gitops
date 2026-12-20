variable "name" {
  description = "Name for the vaults, plan, selection and backup role."
  type        = string
}

variable "resource_arns" {
  description = "ARNs of the resources to back up."
  type        = list(string)
}

variable "daily_schedule" {
  description = "Cron expression (UTC) for the daily rule. Keep it clear of the RDS backup and maintenance windows."
  type        = string
  default     = "cron(0 22 * * ? *)"
}

variable "daily_retention_days" {
  description = "Days a daily recovery point, and its copy, are kept."
  type        = number
  default     = 35
}

variable "monthly_schedule" {
  description = "Cron expression (UTC) for the monthly rule."
  type        = string
  default     = "cron(0 22 1 * ? *)"
}

variable "monthly_retention_days" {
  description = "Days a monthly recovery point, and its copy, are kept."
  type        = number
  default     = 365
}

variable "lock_min_retention_days" {
  description = "Vault lock minimum: no recovery point can be deleted or set to expire sooner than this."
  type        = number
  default     = 7

  validation {
    condition     = var.lock_min_retention_days >= 1 && var.lock_min_retention_days <= min(var.daily_retention_days, var.monthly_retention_days)
    error_message = "The vault lock minimum must be at least one day and no longer than the shortest rule retention, or the lock rejects that rule's recovery points."
  }
}

variable "copy_region" {
  description = "Region to copy every recovery point to. null keeps backups in the home region only."
  type        = string
  default     = null
}

variable "sns_topic_arn" {
  description = "SNS topic for failed backup and copy jobs. Its policy must allow events.amazonaws.com to publish."
  type        = string
}

variable "tags" {
  description = "Extra tags for resources in this module and for recovery points."
  type        = map(string)
  default     = {}
}
