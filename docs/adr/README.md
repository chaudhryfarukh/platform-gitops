# Architecture decision records

Short records of decisions that are expensive to reverse, with the
alternatives that were considered. A superseded record stays in place with
its status changed and a link to the one that replaces it.

| ADR | Decision |
| --- | --- |
| [0001](0001-eks-over-ecs.md) | EKS rather than ECS |
| [0002](0002-argo-cd.md) | Argo CD, one instance per cluster, app of apps |
| [0003](0003-secrets.md) | Secrets Manager, External Secrets and IRSA; RDS-managed password |
| [0004](0004-migrations.md) | One migration Job per release, not an initContainer |
| [0005](0005-cost.md) | Cost estimate and the trade-offs it drove |
| [0006](0006-region.md) | me-central-1, with eu-west-2 as the recovery option |
| [0007](0007-backups-and-dr.md) | RDS PITR plus AWS Backup, cross-region copies behind `dr_region` |
