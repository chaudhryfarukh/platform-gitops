variable "name" {
  description = "Name prefix for the topic and its KMS key."
  type        = string
}

variable "publisher_services" {
  description = "AWS service principals allowed to publish to the topic, for this account only."
  type        = list(string)
  default     = ["budgets.amazonaws.com", "backup.amazonaws.com"]
}

variable "email_endpoints" {
  description = "Email addresses to subscribe. Use a team list, not a person; each must confirm the subscription."
  type        = list(string)
  default     = []
}

variable "tags" {
  description = "Extra tags for resources in this module."
  type        = map(string)
  default     = {}
}
