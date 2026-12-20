# budget

A monthly cost budget for the whole account, with notifications to an SNS
topic at 80% and 100% of actual spend and at 100% of forecasted spend.
Credits and refunds are excluded so they cannot mask a cost increase.

The forecast needs a few weeks of billing history before it is meaningful;
in a new account expect the forecasted notification to be noisy or silent
for the first month.

```hcl
module "budget" {
  source = "../../modules/budget"

  name              = "ledgerflow-prod"
  monthly_limit_usd = 1000
  sns_topic_arn     = module.notifications.topic_arn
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
| monthly\_limit\_usd | Monthly cost budget for the account in USD, before credits and refunds. | `number` | n/a | yes |
| name | Budget name prefix, usually the environment name. | `string` | n/a | yes |
| sns\_topic\_arn | Topic that receives threshold notifications (modules/notifications). | `string` | n/a | yes |
| tags | Extra tags for resources in this module. | `map(string)` | `{}` | no |

### Outputs

| Name | Description |
| ---- | ----------- |
| name | Budget name, as shown in the Billing console. |
<!-- END_TF_DOCS -->
