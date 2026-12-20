# The bucket is created by terraform/bootstrap in the staging account. Locking
# uses an S3 lock object next to the state, so there is no DynamoDB table.
terraform {
  backend "s3" {
    bucket       = "ledgerflow-tfstate-111111111111"
    key          = "platform/staging.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}
