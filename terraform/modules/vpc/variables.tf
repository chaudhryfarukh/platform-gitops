variable "name" {
  description = "Name prefix for every resource in the VPC."
  type        = string
}

variable "cidr" {
  description = "VPC CIDR. Must be a /16: subnets are carved with fixed offsets (see locals in main.tf)."
  type        = string

  validation {
    condition     = can(cidrnetmask(var.cidr)) && endswith(var.cidr, "/16")
    error_message = "cidr must be a valid /16 block."
  }
}

variable "azs" {
  description = "Availability zones to spread subnets across. Three gives EKS and RDS Multi-AZ room to fail over."
  type        = list(string)

  validation {
    condition     = length(var.azs) >= 2 && length(var.azs) <= 4
    error_message = "Use between two and four availability zones."
  }
}

variable "cluster_name" {
  description = "EKS cluster name, used for the subnet tags the AWS Load Balancer Controller discovers."
  type        = string
}

variable "single_nat_gateway" {
  description = "One shared NAT gateway instead of one per AZ. Cheaper, but an AZ outage takes out egress for the whole VPC."
  type        = bool
  default     = false
}

variable "flow_log_retention_days" {
  description = "Retention for VPC flow logs in CloudWatch."
  type        = number
  default     = 365
}

variable "tags" {
  description = "Extra tags for resources in this module (provider default_tags still apply)."
  type        = map(string)
  default     = {}
}
