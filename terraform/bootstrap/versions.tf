terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.75"
    }
  }

  # Local state on purpose: this creates the bucket every other root module
  # stores its state in. After the first apply the state can be migrated into
  # that bucket with `terraform init -migrate-state` (see README).
}
