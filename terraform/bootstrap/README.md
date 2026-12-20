# bootstrap

Run once per AWS account, by a human with admin credentials, before anything
else. It creates:

- the S3 bucket for Terraform state (versioned, KMS-encrypted, TLS-only, no
  public access), with locking done by S3 lock objects (`use_lockfile`), so
  there is no DynamoDB table;
- the GitHub Actions OIDC provider;
- `platform-gitops-plan`: assumable from any pull request in this repository,
  `ReadOnlyAccess` plus state access, explicitly denied secret values;
- `platform-gitops-apply`: assumable only from the GitHub environment named
  after this account's environment (`staging` or `prod`), which is configured
  with required reviewers and a `main`-only deployment branch rule.

`me-central-1` is an opt-in region: enable it in each account first (account
settings, or `aws account enable-region --region-name me-central-1`), or
every regional call fails with an authorization error that does not mention
the region.

```sh
cd terraform/bootstrap
terraform init
terraform apply -var-file=staging.tfvars   # with staging-account credentials
```

The bootstrap keeps local state because the bucket does not exist yet. One
state file per account is awkward to keep locally, so after the first apply
add a `backend "s3"` block pointing at the new bucket (key
`bootstrap.tfstate`) and run `terraform init -migrate-state`. Use a separate
working copy per account.

<!-- BEGIN_TF_DOCS -->
### Requirements

| Name | Version |
| ---- | ------- |
| terraform | >= 1.10 |
| aws | ~> 6.75 |

### Providers

| Name | Version |
| ---- | ------- |
| aws | ~> 6.75 |

### Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| account\_id | AWS account being bootstrapped. The provider refuses to run against any other. | `string` | n/a | yes |
| create\_github\_oidc\_provider | Create the token.actions.githubusercontent.com provider. Set to false if the account already has one. | `bool` | `true` | no |
| environment | Environment that lives in this account (staging or prod); becomes the GitHub environment name in the apply role trust policy. | `string` | n/a | yes |
| github\_repository | owner/name of the repository whose workflows may assume the CI roles. | `string` | n/a | yes |
| region | Region for the state bucket. | `string` | n/a | yes |

### Outputs

| Name | Description |
| ---- | ----------- |
| apply\_role\_arn | Role the main-branch workflow assumes for terraform apply. |
| plan\_role\_arn | Role the pull request workflow assumes for terraform plan. |
| state\_bucket | Bucket for the environment's backend block. |
<!-- END_TF_DOCS -->
