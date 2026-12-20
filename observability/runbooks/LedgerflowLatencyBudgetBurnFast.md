# LedgerflowLatencyBudgetBurnFast

**Severity:** page. **SLO:** 99% of API requests complete within 250 ms over 30 days.
Measured with the `le="0.25"` bucket of `ledgerflow_http_request_duration_seconds`.

## Meaning

More than 14.4% of requests over the last hour and 5 minutes (or 6% over 6
hours and 30 minutes) took longer than 250 ms. Clients with tight timeouts
start failing soon after this.

## First five minutes

1. Rollout in progress? Abort it as in
   [LedgerflowAvailabilityBudgetBurnFast](LedgerflowAvailabilityBudgetBurnFast.md).
   The canary analysis should have caught a p95 regression, but it only sees
   the canary's share of traffic.
2. CPU saturation? Dashboard "CPU by pod" next to the HPA:
   ```sh
   kubectl -n ledgerflow get hpa ledgerflow
   ```
   If the HPA is at `maxReplicas`, raise it in `charts/ledgerflow/values-prod.yaml`
   (and check the node group has room).
3. Database? Slow queries are logged by RDS above 500 ms:
   CloudWatch log group `/aws/rds/instance/ledgerflow-prod/postgresql`. Lock
   waits are logged too; a long-running transaction holding row locks on hot
   accounts shows up there.

## Common causes

- Pods throttled or under-provisioned after a traffic increase.
- Lock contention on a few hot accounts. Every deposit and withdrawal in a
  currency locks that currency's settlement account, a known ledgerflow
  limitation; a burst of them queues behind one row. ledgerflow sets
  `lock_timeout` to 5 s and `statement_timeout` to 10 s, so the worst cases
  turn into 5xx rather than hanging.
- Requests waiting for a database connection: per-pod pool size is
  `pool_max_conns` in `DATABASE_URL` (default 4 on 2-vCPU nodes).
- RDS storage autoscaling or a burst-credit drop on smaller instance classes.

## Escalate

If not mitigated in 30 minutes, page the ledgerflow owning team lead.
