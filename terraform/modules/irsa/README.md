# irsa

An IAM role that exactly one set of Kubernetes service accounts can assume
through the cluster's OIDC provider (IAM Roles for Service Accounts).

The trust policy always pins both `aud` and `sub`. Wildcards in service
account names are rejected by variable validation: a role that "any service
account in the namespace" can assume tends to end up assumed by things
nobody intended.

Inline policies are passed as a map with static keys because the policy
documents usually reference ARNs that are unknown until apply.

```hcl
module "ledgerflow_secrets_irsa" {
  source = "../../modules/irsa"

  name              = "ledgerflow-prod-app-secrets"
  oidc_provider_arn = module.eks.oidc_provider_arn
  service_accounts  = ["ledgerflow:ledgerflow-secrets"]
  inline_policies = {
    read-secrets = data.aws_iam_policy_document.ledgerflow_secrets.json
  }
}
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
| inline\_policies | Inline policy documents keyed by policy name. Keys must be static; values may be computed. | `map(string)` | `{}` | no |
| managed\_policy\_arns | AWS-managed policies to attach, for components whose upstream policy is maintained by AWS. | `list(string)` | `[]` | no |
| name | IAM role name. | `string` | n/a | yes |
| oidc\_provider\_arn | ARN of the cluster's IAM OIDC provider. | `string` | n/a | yes |
| service\_accounts | Service accounts allowed to assume the role, as "namespace:name". | `list(string)` | n/a | yes |
| tags | Extra tags for the role. | `map(string)` | `{}` | no |

### Outputs

| Name | Description |
| ---- | ----------- |
| role\_arn | Role ARN, for the eks.amazonaws.com/role-arn service account annotation. |
| role\_name | Role name. |
<!-- END_TF_DOCS -->
