# 0006: Primary region me-central-1, eu-west-2 as the recovery option

- Status: accepted
- Date: 2026-12-20

## Context

ledgerflow holds a ledger of customer transfers for users in the Gulf. The
region decides latency for those users, where the data sits, which instance
types are on offer and what everything costs.

## Decision

- Run both environments in `me-central-1` (UAE). It has three AZs, which the
  zone spread, the per-AZ NAT gateways and Multi-AZ RDS depend on.
- Keep `eu-west-2` (London) as the documented alternative and the intended
  target for cross-region recovery. It has a broad service and instance
  catalogue and reasonable latency to the Gulf.
- Prefer established instance families (m5 and m6i for nodes, m6g and t4g
  for RDS) over the newest generation, which tends to reach this region
  later. The types are set in the environment roots, so moving up is a
  one-line change once the offering is confirmed.

## Consequences

- `me-central-1` is an opt-in region. Each account has to enable it before
  bootstrap, and STS tokens must come from the regional endpoint (the GitHub
  Actions credentials step already uses it).
- Prices are higher than in the large US and EU regions; see
  [ADR 0005](0005-cost.md).
- New instance generations and some managed services arrive here later than
  elsewhere. Check `aws ec2 describe-instance-type-offerings --location-type
  availability-zone --region me-central-1` before changing node types.
- Cross-region recovery is built but switched per environment with
  `dr_region`: staging replicates to `eu-west-2`, prod does not until step 1
  below is answered. Recovery point and time targets are in
  [ADR 0007](0007-backups-and-dr.md).

## Path to a second region

1. Confirm that keeping a copy of ledger data in `eu-west-2` is allowed for
   the customers and regulators involved. This decides whether the next steps
   happen at all.
2. Replicate RDS automated backups (or run a cross-region read replica) into
   `eu-west-2`, encrypted with a key in that region. Done for automated
   backups and AWS Backup copies, behind `dr_region`
   ([ADR 0007](0007-backups-and-dr.md)).
3. Add `terraform/environments/prod-euw2` with the same modules and a
   non-overlapping CIDR, and a matching `values-prod-euw2.yaml` in
   `gitops/root`. Argo CD in that cluster reconciles the same Git state.
4. Decide on the failover mechanism (Route 53 health checks and DNS failover
   for the internal API) and rehearse it.
