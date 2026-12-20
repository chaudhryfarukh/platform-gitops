variable "name" {
  description = "Name prefix for the KMS key alias."
  type        = string
}

variable "secrets" {
  description = <<-EOT
    Secrets to create, keyed by Secrets Manager name, value is the description.
    Only the containers are created: values are written out of band
    (aws secretsmanager put-secret-value) so they never land in Terraform state.
  EOT
  type        = map(string)
}

variable "recovery_window_days" {
  description = "Days a deleted secret can be restored. 0 deletes immediately (staging teardown only)."
  type        = number
  default     = 30
}

variable "tags" {
  description = "Extra tags for resources in this module."
  type        = map(string)
  default     = {}
}
