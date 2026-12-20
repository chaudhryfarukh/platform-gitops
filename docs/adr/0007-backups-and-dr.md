# 0007: Backups and disaster recovery

- Status: accepted
- Date: 2026-12-20

## Context

ledgerflow is a ledger: losing committed transfers is worse than being down
for a while. A review of what `rds-postgres` already did found:

- RDS automated backups give point-in-time recovery for 35 days in prod and
  7 in staging, and survive deletion of the instance
  (`delete_automated_backups = false`). A final snapshot is taken on delete.
- All of it lives in the same account and region as the instance. Nothing
  survives a regional outage, and nothing is kept longer than 35 days.
- Every backup of the instance is encrypted with the instance's KMS key.
  `terraform destroy` schedules that key for deletion, which makes the
  retained backups and the final snapshot unreadable once the window ends.
- Nobody had restored anything, and a restore produces a new instance with a
  new endpoint and a new RDS-managed secret, while the chart values and the
  IAM policies point at the old ones.

[ADR 0006](0006-region.md) names `eu-west-2` as the recovery region but makes
copying ledger data there conditional on a residency check that has not
happened yet.

## Decision

- **RDS automated backups stay the point-in-time mechanism.** AWS Backup can
  manage RDS PITR as "continuous backup", but it then owns the instance's
  `backup_retention_period`, which Terraform also sets, and it offers nothing
  native PITR lacks.
- **AWS Backup adds what RDS lacks** (`terraform/modules/backup`): daily
  recovery points kept 35 days and monthly ones kept 365 days, in a vault with
  a governance-mode vault lock, at 22:00 UTC, clear of the RDS backup and
  maintenance windows. They do not go away with the instance, and deleting
  one early means removing the lock first.
- **Cross-region, when `dr_region` is set**, two things happen:
  - RDS replicates automated backups, transaction logs included, to that
    region. This is what a regional restore uses: any second in the window.
  - AWS Backup copies every daily and monthly recovery point to a locked vault
    there. This is the long-retention, harder-to-delete copy.
  Both use KMS keys created in that region, so they do not depend on the home
  region's keys.
- **Staging sets `dr_region = "eu-west-2"` now.** It holds test data only, so
  there is no residency question, and it is where the cross-region restore is
  rehearsed. **Prod leaves it unset** until ADR 0006 step 1 is answered; then
  it is one line in `terraform.tfvars`.
- **Failed, aborted, expired or partial backup and copy jobs alert** through
  EventBridge to the account alerts topic. Successful jobs send nothing.
- The KMS keys keep the maximum 30-day deletion window, and the runbook says
  to cancel the deletion when an environment is torn down but its backups
  are kept.

## Targets

These are targets, not measurements. Each restore drill records the actual
numbers in the [drill log](../runbooks/disaster-recovery.md#drill-log); a
target that drills keep missing gets revisited, not quietly kept.

| Scenario | RPO target | RTO target | Recovery from |
| --- | --- | --- | --- |
| One AZ lost (prod) | 0 | 5 min | Multi-AZ failover, no action |
| Bad data written (bug, operator error) | 5 min before the bad write | 2 h | PITR in the home region |
| Instance deleted | 5 min before deletion | 2 h | Retained automated backups, else the final snapshot |
| Backups deleted or corrupted in the home region | 24 h | 4 h | AWS Backup vault, else the copy in `dr_region` |
| Region lost, `dr_region` set | 15 min | 24 h | Replicated automated backups, environment rebuilt from this repository |
| Region lost, `dr_region` unset (prod today) | none | none | Nothing outside the region; wait for it to return |

The 24-hour RTO for a lost region is the time to build a whole environment
in `eu-west-2` and restore into it. That environment does not exist as code
yet (ADR 0006, step 3), and the procedure has not been rehearsed end to end.

## Consequences

- Backup storage grows by the monthly points (incremental after the first)
  and, with copies on, by a second copy plus inter-region transfer. Recovery
  points carry the default cost allocation tags, so this shows up under
  ledgerflow in the bill.
- Governance mode can be lifted by an administrator. Compliance mode cannot
  be undone after its grace period by anyone, AWS included; choose it when
  someone owns a written retention requirement, not before.
- Replication of automated backups is only offered between certain region
  pairs. Check before enabling a new pair:
  `aws rds describe-source-regions --region eu-west-2 --region-name me-central-1`
  must report `SupportsDBInstanceAutomatedBackupsReplication: true`.
- A resource that silently drops out of the backup selection fails no job, so
  nothing alerts. The monthly restore drill is what notices.
- Restore drills are manual. AWS Backup restore testing could run them on a
  schedule; it needs restore metadata (subnet group, security group) per
  resource and is the next step once the manual drill has settled.
