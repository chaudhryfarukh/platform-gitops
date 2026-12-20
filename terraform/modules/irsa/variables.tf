variable "name" {
  description = "IAM role name."
  type        = string
}

variable "oidc_provider_arn" {
  description = "ARN of the cluster's IAM OIDC provider."
  type        = string
}

variable "service_accounts" {
  description = "Service accounts allowed to assume the role, as \"namespace:name\"."
  type        = list(string)

  validation {
    condition     = length(var.service_accounts) > 0 && alltrue([for sa in var.service_accounts : can(regex("^[a-z0-9-]+:[a-z0-9-]+$", sa))])
    error_message = "Each entry must look like \"namespace:serviceaccount\"; wildcards are not allowed."
  }
}

variable "inline_policies" {
  description = "Inline policy documents keyed by policy name. Keys must be static; values may be computed."
  type        = map(string)
  default     = {}
}

variable "managed_policy_arns" {
  description = "AWS-managed policies to attach, for components whose upstream policy is maintained by AWS."
  type        = list(string)
  default     = []
}

variable "tags" {
  description = "Extra tags for the role."
  type        = map(string)
  default     = {}
}
