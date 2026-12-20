# backup

AWS Backup for resources that need copies outside their own service: a
daily and a monthly rule into a locked vault, optionally copied to a second
region under a key that lives there. Used for the RDS instance, alongside
its own automated backups (see
[ADR 0007](../../../docs/adr/0007-backups-and-dr.md) for why both).

- Daily recovery points at 22:00 UTC are kept 35 days, monthly ones 365
  days. 22:00 UTC is clear of the RDS backup window (02:00-03:00) and
  maintenance window; AWS advises against overlapping them.
- Both vaults have a governance-mode vault lock: recovery points cannot be
  deleted or set to expire before `lock_min_retention_days`, nor kept longer
  than the longest rule, except by principals allowed to remove the lock.
- With `copy_region` set, every recovery point is copied to a vault in that
  region, encrypted with a key created there.
- Recovery points get the provider's default tags plus `BackupRule`, so
  backup storage shows up under the same cost allocation tags as the rest.
- Failed, aborted, expired and partial backup and copy jobs go to
  `sns_topic_arn` through EventBridge. Successful jobs send nothing.

Not covered: a plan that silently stops selecting a resource does not fail
any job, so nothing alerts. The restore drill in
[the DR runbook](../../../docs/runbooks/disaster-recovery.md) is what catches
that.

```hcl
module "backup" {
  source = "../../modules/backup"

  name          = "ledgerflow-prod"
  resource_arns = [module.rds.arn]
  copy_region   = "eu-west-2"
  sns_topic_arn = module.notifications.topic_arn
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
| copy\_region | Region to copy every recovery point to. null keeps backups in the home region only. | `string` | `null` | no |
| daily\_retention\_days | Days a daily recovery point, and its copy, are kept. | `number` | `35` | no |
| daily\_schedule | Cron expression (UTC) for the daily rule. Keep it clear of the RDS backup and maintenance windows. | `string` | `"cron(0 22 * * ? *)"` | no |
| lock\_min\_retention\_days | Vault lock minimum: no recovery point can be deleted or set to expire sooner than this. | `number` | `7` | no |
| monthly\_retention\_days | Days a monthly recovery point, and its copy, are kept. | `number` | `365` | no |
| monthly\_schedule | Cron expression (UTC) for the monthly rule. | `string` | `"cron(0 22 1 * ? *)"` | no |
| name | Name for the vaults, plan, selection and backup role. | `string` | n/a | yes |
| resource\_arns | ARNs of the resources to back up. | `list(string)` | n/a | yes |
| sns\_topic\_arn | SNS topic for failed backup and copy jobs. Its policy must allow events.amazonaws.com to publish. | `string` | n/a | yes |
| tags | Extra tags for resources in this module and for recovery points. | `map(string)` | `{}` | no |

### Outputs

| Name | Description |
| ---- | ----------- |
| copy\_vault\_arn | Vault in copy\_region, or null when copies are off. |
| plan\_id | Backup plan ID. |
| role\_arn | Role AWS Backup uses for backup and restore jobs, also usable for on-demand restores in a drill. |
| vault\_name | Vault in the home region. |
<!-- END_TF_DOCS -->
