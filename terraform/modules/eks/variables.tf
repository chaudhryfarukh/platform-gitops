variable "name" {
  description = "Cluster name."
  type        = string
}

variable "kubernetes_version" {
  description = "EKS control plane version. Node groups and the core add-ons follow it in the same apply."
  type        = string
}

variable "subnet_ids" {
  description = "Private subnets for the control plane ENIs and the node groups."
  type        = list(string)
}

variable "endpoint_public_access" {
  description = "Expose the API server endpoint publicly (restricted by public_access_cidrs). The private endpoint is always on."
  type        = bool
  default     = false
}

variable "public_access_cidrs" {
  description = "CIDRs allowed to reach the public API endpoint. Ignored when endpoint_public_access is false."
  type        = list(string)
  default     = []

  validation {
    condition     = !contains(var.public_access_cidrs, "0.0.0.0/0")
    error_message = "Do not open the API server to the whole internet; list VPN or office egress CIDRs."
  }
}

variable "admin_role_arns" {
  description = "IAM roles (SSO permission sets, break-glass) granted cluster-admin through EKS access entries."
  type        = list(string)
  default     = []
}

variable "node_groups" {
  description = "Managed node groups keyed by name."
  type = map(object({
    instance_types = list(string)
    capacity_type  = optional(string, "ON_DEMAND")
    min_size       = number
    max_size       = number
    desired_size   = number
    disk_size_gb   = optional(number, 50)
    labels         = optional(map(string), {})
  }))

  validation {
    condition     = alltrue([for ng in values(var.node_groups) : contains(["ON_DEMAND", "SPOT"], ng.capacity_type)])
    error_message = "capacity_type must be ON_DEMAND or SPOT."
  }
}

variable "node_release_version" {
  description = "EKS-optimized AL2023 AMI release for all node groups, such as \"1.35.2-20261210\". null leaves the groups on the release they run (the newest one when they were created or last upgraded). Changing it replaces the nodes a third at a time."
  type        = string
  default     = null

  # A release belongs to one Kubernetes minor, so the two change together.
  validation {
    condition     = var.node_release_version == null ? true : startswith(var.node_release_version, "${var.kubernetes_version}.")
    error_message = "node_release_version must be a release for kubernetes_version (\"<kubernetes_version>.<patch>-<date>\"); raise both in the same change."
  }
}

variable "log_retention_days" {
  description = "Retention for control plane logs."
  type        = number
  default     = 365
}

variable "deletion_protection" {
  description = "Block cluster deletion at the API level."
  type        = bool
  default     = true
}

variable "tags" {
  description = "Extra tags for resources in this module."
  type        = map(string)
  default     = {}
}
