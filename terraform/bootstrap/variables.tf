variable "account_id" {
  description = "AWS account being bootstrapped. The provider refuses to run against any other."
  type        = string
}

variable "region" {
  description = "Region for the state bucket."
  type        = string
}

variable "environment" {
  description = "Environment that lives in this account (staging or prod); becomes the GitHub environment name in the apply role trust policy."
  type        = string

  validation {
    condition     = contains(["staging", "prod"], var.environment)
    error_message = "environment must be staging or prod."
  }
}

variable "github_repository" {
  description = "owner/name of the repository whose workflows may assume the CI roles."
  type        = string
}

variable "create_github_oidc_provider" {
  description = "Create the token.actions.githubusercontent.com provider. Set to false if the account already has one."
  type        = bool
  default     = true
}
