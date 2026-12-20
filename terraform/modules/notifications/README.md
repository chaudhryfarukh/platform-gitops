# notifications

One KMS-encrypted SNS topic per account for alerts that AWS services raise
themselves rather than Prometheus: budget thresholds, and AWS Backup job
failures routed through an EventBridge rule. Both services publish only for
this account (`aws:SourceAccount`), and the key policy lets them generate
data keys for the encrypted topic and nothing else.

Email subscriptions can be listed in `email_endpoints`; each has to be
confirmed from the inbox before anything is delivered. To page instead,
subscribe the on-call tool's SNS integration endpoint outside Terraform, so
its URL (which embeds a key) stays out of state and git.

```hcl
module "notifications" {
  source = "../../modules/notifications"

  name            = "ledgerflow-prod"
  email_endpoints = ["platform-alerts@ledgerflow.example.com"]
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
| email\_endpoints | Email addresses to subscribe. Use a team list, not a person; each must confirm the subscription. | `list(string)` | `[]` | no |
| name | Name prefix for the topic and its KMS key. | `string` | n/a | yes |
| publisher\_services | AWS service principals allowed to publish to the topic, for this account only. | `list(string)` | <pre>[<br/>  "budgets.amazonaws.com",<br/>  "events.amazonaws.com"<br/>]</pre> | no |
| tags | Extra tags for resources in this module. | `map(string)` | `{}` | no |

### Outputs

| Name | Description |
| ---- | ----------- |
| topic\_arn | SNS topic for account-level alerts (budgets, backup jobs). |
<!-- END_TF_DOCS -->
