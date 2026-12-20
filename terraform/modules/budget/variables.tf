variable "name" {
  description = "Budget name prefix, usually the environment name."
  type        = string
}

variable "monthly_limit_usd" {
  description = "Monthly cost budget for the account in USD, before credits and refunds."
  type        = number

  validation {
    condition     = var.monthly_limit_usd > 0
    error_message = "The monthly limit must be positive."
  }
}

variable "sns_topic_arn" {
  description = "Topic that receives threshold notifications (modules/notifications)."
  type        = string
}

variable "tags" {
  description = "Extra tags for resources in this module."
  type        = map(string)
  default     = {}
}
