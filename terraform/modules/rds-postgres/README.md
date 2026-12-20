# rds-postgres

Single PostgreSQL instance for ledgerflow, in isolated subnets, reachable only
from the security groups passed in.

- The master password is generated and rotated by RDS
  (`manage_master_user_password`) and never appears in Terraform state. The
  secret is encrypted with this module's KMS key; External Secrets reads it and
  builds `DATABASE_URL` inside the cluster.
- `rds.force_ssl = 1`, storage encryption with a customer managed key,
  deletion protection and a final snapshot by default.
- Slow queries (> 500 ms), DDL and lock waits are logged and exported to
  CloudWatch. Full statement logging is off on purpose: it would write
  transfer payloads into logs.
- `idle_in_transaction_session_timeout` is 60 s so a stuck client cannot hold
  row locks on balances indefinitely.
- Multi-AZ is a required input rather than a default, so each environment
  states its choice.
- Automated backups (point-in-time recovery) are kept for
  `backup_retention_days` and survive deletion of the instance
  (`delete_automated_backups = false`). With `backup_replica_region` set, RDS
  also replicates them, transaction logs included, to that region under a key
  created there, so a restore in the other region can pick any second inside
  the window.
- Every backup of the instance, including AWS Backup recovery points in the
  same region, is encrypted with the module's KMS key. The key has the
  maximum 30-day deletion window; destroying the module without cancelling
  the key deletion loses those backups after that.

```hcl
module "rds" {
  source = "../../modules/rds-postgres"

  name           = "ledgerflow-prod"
  vpc_id         = module.vpc.vpc_id
  subnet_ids     = module.vpc.database_subnet_ids
  instance_class = "db.m6g.large"
  multi_az       = true

  allowed_security_groups = {
    eks-cluster = module.eks.cluster_security_group_id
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
| allocated\_storage\_gb | Initial gp3 storage. | `number` | `50` | no |
| allowed\_security\_groups | Security groups allowed to connect on 5432, keyed by a static label (the IDs are usually unknown until apply). | `map(string)` | n/a | yes |
| apply\_immediately | Apply modifications now instead of in the maintenance window. | `bool` | `false` | no |
| backup\_replica\_region | Region to replicate automated backups to for cross-region point-in-time recovery. null turns replication off. | `string` | `null` | no |
| backup\_replica\_retention\_days | Retention of the replicated automated backups. null uses backup\_retention\_days. | `number` | `null` | no |
| backup\_retention\_days | Automated backup (PITR) retention. | `number` | `14` | no |
| database\_name | Database created at launch. | `string` | `"ledgerflow"` | no |
| deletion\_protection | Block deletion at the API level. | `bool` | `true` | no |
| engine\_version | PostgreSQL major version. Minor versions are applied by RDS in the maintenance window. | `string` | `"16"` | no |
| instance\_class | RDS instance class. | `string` | n/a | yes |
| log\_retention\_days | Retention for exported PostgreSQL logs. | `number` | `365` | no |
| master\_username | Master user name. The password is generated and rotated by RDS in Secrets Manager. | `string` | `"ledgerflow"` | no |
| max\_allocated\_storage\_gb | Upper bound for storage autoscaling. | `number` | `200` | no |
| multi\_az | Synchronous standby in a second AZ with automatic failover. | `bool` | n/a | yes |
| name | Identifier for the instance and its supporting resources. | `string` | n/a | yes |
| subnet\_ids | Isolated database subnets, one per AZ. | `list(string)` | n/a | yes |
| tags | Extra tags for resources in this module. | `map(string)` | `{}` | no |
| vpc\_id | VPC for the database security group. | `string` | n/a | yes |

### Outputs

| Name | Description |
| ---- | ----------- |
| address | Hostname of the instance (follows the primary on Multi-AZ failover). |
| arn | Instance ARN, for AWS Backup selections. |
| backup\_replica\_arn | ARN of the replicated automated backups in the replica region, or null. |
| database\_name | Name of the initial database. |
| kms\_key\_arn | KMS key encrypting storage and the master secret; readers of the secret need kms:Decrypt on it. |
| master\_user\_secret\_arn | ARN of the RDS-managed Secrets Manager secret holding username and password. |
| port | PostgreSQL port. |
| security\_group\_id | Security group attached to the instance. |
<!-- END_TF_DOCS -->
