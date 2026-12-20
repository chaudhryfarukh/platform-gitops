# The bucket is created by terraform/bootstrap in the prod account. Locking uses
# an S3 lock object next to the state, so there is no DynamoDB table to manage.
terraform {
  backend "s3" {
    bucket       = "ledgerflow-tfstate-604197385521"
    key          = "platform/prod.tfstate"
    region       = "me-central-1"
    encrypt      = true
    use_lockfile = true
  }
}
