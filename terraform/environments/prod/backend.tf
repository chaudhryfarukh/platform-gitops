# The bucket is created by terraform/bootstrap in the prod account. Locking uses
# an S3 lock object next to the state, so there is no DynamoDB table to manage.
terraform {
  backend "s3" {
    bucket       = "ledgerflow-tfstate-222222222222"
    key          = "platform/prod.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}
