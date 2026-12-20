# The bucket is created by terraform/bootstrap in the staging account. Locking
# uses an S3 lock object next to the state, so there is no DynamoDB table.
terraform {
  backend "s3" {
    bucket       = "ledgerflow-tfstate-318745902163"
    key          = "platform/staging.tfstate"
    region       = "me-central-1"
    encrypt      = true
    use_lockfile = true
  }
}
