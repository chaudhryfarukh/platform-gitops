# Disaster recovery

How to get the ledgerflow database back, and how to prove regularly that it
can be done. Why the backups look the way they do, and the RPO and RTO
targets, are in [ADR 0007](../adr/0007-backups-and-dr.md).

Commands use prod names; replace `prod` with `staging` where needed. Every
restore creates a new instance. Nothing here modifies the running instance
until "Cut over".

## What exists

| Copy | Where | Kept | Restore to |
| --- | --- | --- | --- |
| Automated backups | home region | 35 days prod, 7 staging | any second in the window |
| Replicated automated backups | `dr_region` (staging today) | same | any second in the window |
| AWS Backup daily / monthly | vault `ledgerflow-<env>` | 35 / 365 days | the recovery point's time |
| AWS Backup copies | vault `ledgerflow-<env>-copy` in `dr_region` | 35 / 365 days | the recovery point's time |
| Final snapshot | home region | until deleted | the moment of deletion |

## Restore in the home region

Use this for bad data (a bug, a wrong manual change) or a deleted instance.

### 1. Stop writes

Every write after the restore point that is still accepted widens the gap
you will have to reconcile. Argo CD would undo a manual scale-down, so turn
off its automation for the root app and for ledgerflow first:

```sh
argocd app set root --sync-policy none
argocd app set ledgerflow --sync-policy none
kubectl -n ledgerflow delete hpa ledgerflow
kubectl -n ledgerflow scale rollout ledgerflow --replicas=0
```

The ALB answers 503 while no pod is registered. Note the time.

### 2. Pick the restore point

- Bad data: the last second before the first bad write. Find it in the
  application logs or in `journal_entries.created_at` on the current
  instance, which still exists.
- Deleted instance: the latest restorable time of the retained backups
  (`aws rds describe-db-instance-automated-backups --db-instance-identifier ledgerflow-prod`).

### 3. Restore

```sh
aws rds restore-db-instance-to-point-in-time \
  --source-db-instance-identifier ledgerflow-prod \
  --restore-time 2026-01-31T09:41:00Z \
  --target-db-instance-identifier ledgerflow-prod-restore \
  --db-subnet-group-name ledgerflow-prod \
  --vpc-security-group-ids <security group of ledgerflow-prod> \
  --db-parameter-group-name <parameter group of ledgerflow-prod> \
  --db-instance-class db.m6g.large --multi-az \
  --copy-tags-to-snapshot --deletion-protection
aws rds wait db-instance-available --db-instance-identifier ledgerflow-prod-restore
```

For a deleted instance, replace `--source-db-instance-identifier` with
`--source-dbi-resource-id` from the retained backup. Storage encryption
follows the source, under the same key.

Then give the restored instance its own RDS-managed master secret and its
own point-in-time recovery. Without the second, a mistake on the restored
database has nothing to go back to:

```sh
aws rds modify-db-instance --db-instance-identifier ledgerflow-prod-restore \
  --manage-master-user-password \
  --master-user-secret-kms-key-id alias/ledgerflow-prod-rds \
  --backup-retention-period 35 --apply-immediately
```

### 4. Verify before switching

Run [the checks](#checks) against `ledgerflow-prod-restore`. Do not cut over
on a database that fails them.

### 5. Cut over

The chart reaches the database by hostname, and the hostname follows the
instance identifier, so swap identifiers rather than edit values:

```sh
aws rds modify-db-instance --db-instance-identifier ledgerflow-prod \
  --new-db-instance-identifier ledgerflow-prod-pre-restore --apply-immediately
aws rds wait db-instance-available --db-instance-identifier ledgerflow-prod-pre-restore
aws rds modify-db-instance --db-instance-identifier ledgerflow-prod-restore \
  --new-db-instance-identifier ledgerflow-prod --apply-immediately
aws rds wait db-instance-available --db-instance-identifier ledgerflow-prod
```

The instance ARN follows the identifier too, so the AWS Backup selection
covers the restored instance from its next run.

The master secret is new. Bring Terraform and the chart up to date:

1. Move the instance in state:
   ```sh
   cd terraform/environments/prod
   terraform state rm module.rds.aws_db_instance.this
   terraform import module.rds.aws_db_instance.this ledgerflow-prod
   terraform plan
   ```
   The plan updates the secret ARN in the External Secrets IAM policies and,
   with `dr_region` set, replaces the backup replication (it still points at
   the old instance). Anything else in the plan is a setting the restore did
   not carry over; apply it. Prod applies instance changes in the
   maintenance window, so make urgent ones by hand with `--apply-immediately`.
2. Put the new `database_master_secret_arn` output into
   `charts/ledgerflow/values-prod.yaml` and merge it.
3. Turn Argo CD automation back on. It recreates the HPA, runs the migration
   Job (which reapplies any migration newer than the restore point) and
   scales the Rollout back up:
   ```sh
   argocd app set root --sync-policy automated --self-heal --auto-prune
   ```

### 6. Reconcile

Writes accepted between the restore point and step 1 are not in the
restored database, but their webhooks may already have been delivered, so
receivers can hold events for entries that no longer exist. Export them from
the old instance before anything else happens to it:

```sql
SELECT * FROM journal_entries WHERE created_at > '2026-01-31T09:41:00Z' ORDER BY created_at;
SELECT event_id, type, delivered_at FROM outbox_events
 WHERE created_at > '2026-01-31T09:41:00Z' AND delivered_at IS NOT NULL;
```

The owning team decides which to replay and tells the receivers. Events
committed before the restore point but delivered after it go out again;
receivers dedupe on `event_id`.

Keep `ledgerflow-prod-pre-restore` until reconciliation is signed off, then
delete it with a final snapshot.

## Restore in the recovery region

Only possible where `dr_region` is set, which today is staging. This is an
outline: it has not been rehearsed end to end, and the environment it
restores into does not exist as code yet (ADR 0006, step 3).

1. Create `terraform/environments/<env>-euw2` from the existing environment:
   region `eu-west-2`, a CIDR that overlaps neither environment, its own
   state key, `dr_region` unset. Apply everything except `module.rds`
   (`-target` the VPC, EKS and secrets modules).
2. Find the replicated backups without the home region's state:
   `aws rds describe-db-instance-automated-backups --region eu-west-2`.
3. Restore with `--source-db-instance-automated-backups-arn` and
   `--use-latest-restorable-time` into the new VPC's database subnets, with
   `--kms-key-id` and `--master-user-secret-kms-key-id` set to keys in
   `eu-west-2`, then import the instance into the new environment's state as
   in "Cut over".
4. Bootstrap Argo CD in the new cluster with a `values-<env>-euw2.yaml`, run
   [the checks](#checks) and move DNS.

If the replicated backups are unusable, restore the newest recovery point
from the `ledgerflow-<env>-copy` vault instead; the AWS Backup item of the
drill below shows how.

## Tearing down an environment but keeping its backups

`terraform destroy` deletes the instance, then schedules its KMS key for
deletion in 30 days. Every backup of the instance in the home region, AWS
Backup recovery points included, is encrypted with that key and becomes
unreadable after that. The destroy also stops at the backup vaults, which
cannot be deleted while the vault lock keeps recovery points in them.

To keep the backups of, say, staging:

```sh
cd terraform/environments/staging
# Before the destroy: the aliases go away with it.
aws kms describe-key --key-id alias/ledgerflow-staging-rds \
  --query KeyMetadata.KeyId --output text > ~/kept-keys.txt
# Leave the vaults, their keys and the backup plan alone.
terraform state rm module.backup
terraform destroy
# After it: keys whose deletion is cancelled come back disabled.
while read -r key; do
  aws kms cancel-key-deletion --key-id "$key"
  aws kms enable-key --key-id "$key"
done < ~/kept-keys.txt
```

With `dr_region` set, do the same in that region for
`alias/ledgerflow-staging-rds-replica`, which encrypts the replicated
automated backups.

The final snapshot is named `ledgerflow-<env>-final`. Rename or delete the
previous one before destroying the same environment a second time, or the
destroy fails on the name.

## Checks

Run these from a throwaway pod in a scratch namespace (the database
security group admits the cluster, and the ledgerflow namespace's
NetworkPolicy would get in the way). The password is in the restored
instance's own secret.

```sql
-- Every currency nets to zero across all postings. Expect no rows.
SELECT currency, sum(amount) FROM postings GROUP BY currency HAVING sum(amount) <> 0;

-- Stored balances match their postings, on each account's normal side.
-- Expect no rows.
SELECT a.id, a.type, a.balance,
       CASE WHEN a.type IN ('asset', 'expense') THEN 1 ELSE -1 END * coalesce(p.total, 0) AS expected
  FROM accounts a
  LEFT JOIN (SELECT account_id, sum(amount) AS total FROM postings GROUP BY account_id) p
    ON p.account_id = a.id
 WHERE a.balance <> CASE WHEN a.type IN ('asset', 'expense') THEN 1 ELSE -1 END * coalesce(p.total, 0);

-- Newest data: should be just before the restore point.
SELECT max(created_at) FROM journal_entries;

-- Schema version, for the migration Job that runs after cut over.
SELECT max(version) FROM schema_migrations;
```

## Restore drill

Monthly in staging, quarterly against prod into a scratch instance that is
never cut over. Alternate the source so each one is exercised.

- [ ] Open a drill entry in the log below; one person drives, one records
      times.
- [ ] Note the start time and the target restore point.
- [ ] Restore into `ledgerflow-<env>-drill-<yyyymmdd>`:
  - point in time: as in "Restore" above, `--no-multi-az`, any instance
    class large enough to run the checks, no deletion protection;
  - AWS Backup: list recovery points with
    `aws backup list-recovery-points-by-backup-vault --backup-vault-name ledgerflow-<env>`;
    each is an RDS snapshot whose ARN ends in `snapshot:awsbackup:job-...`.
    Pass `awsbackup:job-...` to
    `aws rds restore-db-instance-from-db-snapshot --db-snapshot-identifier`;
  - cross-region (staging): from the replicated automated backups or the
    `-copy` vault in `eu-west-2`, into a subnet group there, checked from a
    CloudShell VPC environment in the same VPC.
- [ ] Note the time the instance became available.
- [ ] Run the checks; note the newest `journal_entries.created_at` and how
      far it is from the target.
- [ ] Note the time the checks passed. Start to here is the measured RTO for
      the drill.
- [ ] Delete the drill instance with `--skip-final-snapshot
      --delete-automated-backups`.
- [ ] Anything that did not match this runbook: fix the runbook in the same
      week.

## Drill log

| Date | Env | Source | Target point | Newest row restored | Available after | Verified after | Notes |
| --- | --- | --- | --- | --- | --- | --- | --- |

No drill has been run yet.
