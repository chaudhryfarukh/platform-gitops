variable "name" {
  description = "Name of the web ACL and prefix for its log group, key and metrics."
  type        = string
}

variable "rate_limit" {
  description = "Requests one source IP may send per window before WAF answers 429 until its rate drops."
  type        = number
  default     = 1200

  validation {
    condition     = var.rate_limit >= 10 && var.rate_limit <= 2000000000
    error_message = "WAF accepts rate limits from 10 to 2,000,000,000."
  }
}

variable "rate_limit_window_seconds" {
  description = "Window over which the rate limit is counted; also sent back as Retry-After."
  type        = number
  default     = 60

  validation {
    condition     = contains([60, 120, 300, 600], var.rate_limit_window_seconds)
    error_message = "WAF supports windows of 60, 120, 300 or 600 seconds."
  }
}

variable "log_retention_days" {
  description = "Retention for the WAF log group."
  type        = number
  default     = 365
}

variable "tags" {
  description = "Extra tags for resources in this module."
  type        = map(string)
  default     = {}
}
