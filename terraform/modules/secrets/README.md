# secrets

Secrets Manager containers plus the KMS key that encrypts them. Terraform
creates the secrets but never their values: an operator writes them with
`aws secretsmanager put-secret-value`, so nothing sensitive ends up in state
or in a plan posted to a pull request.

The key policy delegates to IAM. Readers get `kms:Decrypt` in their own role
policy, conditioned on `kms:ViaService = secretsmanager.<region>.amazonaws.com`
so the key cannot be used directly.

```hcl
module "secrets" {
  source = "../../modules/secrets"

  name = "ledgerflow-prod"
  secrets = {
    "ledgerflow/prod/webhook" = "HMAC key for outgoing webhooks (key: secret)"
  }
}
```

Seeding a value after the first apply:

```sh
aws secretsmanager put-secret-value \
  --secret-id ledgerflow/prod/webhook \
  --secret-string "{\"secret\":\"$(openssl rand -hex 32)\"}"
```

<!-- BEGIN_TF_DOCS -->
### Requirements

| Name | Version |
| ---- | ------- |
| terraform | >= 1.10 |
| aws | >= 6.0, < 7.0 |

### Providers

| Name | Version |
| ---- | ------- |
| aws | >= 6.0, < 7.0 |

### Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| name | Name prefix for the KMS key alias. | `string` | n/a | yes |
| recovery\_window\_days | Days a deleted secret can be restored. 0 deletes immediately (staging teardown only). | `number` | `30` | no |
| secrets | Secrets to create, keyed by Secrets Manager name, value is the description.<br/>Only the containers are created: values are written out of band<br/>(aws secretsmanager put-secret-value) so they never land in Terraform state. | `map(string)` | n/a | yes |
| tags | Extra tags for resources in this module. | `map(string)` | `{}` | no |

### Outputs

| Name | Description |
| ---- | ----------- |
| kms\_key\_arn | KMS key encrypting the secrets. |
| secret\_arns | Secret ARNs keyed by secret name. |
<!-- END_TF_DOCS -->
