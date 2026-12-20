variable "account_id" {
  description = "AWS account for this environment. The provider refuses to run against any other."
  type        = string
}

variable "region" {
  description = "AWS region."
  type        = string
}

variable "kubernetes_version" {
  description = "EKS version."
  type        = string
}

variable "node_release_version" {
  description = "EKS-optimized AMI release for the node groups, such as \"1.35.2-20261210\"; null keeps the current one."
  type        = string
  default     = null
}

variable "admin_role_arns" {
  description = "IAM roles that get cluster-admin through EKS access entries."
  type        = list(string)
}

variable "github_repository" {
  description = "owner/name of this repository, recorded in tags."
  type        = string
}

variable "monthly_budget_usd" {
  description = "Monthly cost budget for this account (see docs/adr/0005-cost.md)."
  type        = number
}

variable "alert_email_endpoints" {
  description = "Email addresses subscribed to budget and backup alerts."
  type        = list(string)
  default     = []
}

variable "dr_region" {
  description = "Region that receives replicated RDS backups and AWS Backup copies (see docs/adr/0007-backups-and-dr.md). null keeps every backup in var.region."
  type        = string
  default     = null

  validation {
    condition     = var.dr_region != var.region
    error_message = "dr_region must differ from region; a copy in the same region does not survive a regional outage."
  }
}
