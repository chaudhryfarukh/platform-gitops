# LedgerflowAvailabilityBudgetBurnFast

**Severity:** page. **SLO:** 99.9% of API requests return non-5xx over 30 days.
Probes and scrapes are excluded; 4xx answers, including declined transfers
(409, 422), count as good.

## Meaning

The 5xx ratio is above 1.44% over both the last hour and the last 5 minutes,
or above 0.6% over both 6 hours and 30 minutes. At that rate the month's
error budget is gone in about two days (or five). Clients are seeing failed
transfers now.

## First five minutes

1. Is a rollout in progress? A canary that started recently is the most
   likely cause.
   ```sh
   kubectl argo rollouts get rollout ledgerflow -n ledgerflow
   ```
   If the canary is still running, abort it: traffic returns to stable at once.
   ```sh
   kubectl argo rollouts abort ledgerflow -n ledgerflow
   ```
   Then revert the image bump PR so Argo CD does not start it again.
2. Which routes and status codes? Dashboard **ledgerflow**, panels
   "Requests per second by status code" and "5xx ratio". 503s on every route
   point at readiness or the database; 500s on one route (labels are mux
   patterns such as `POST /v1/transfers`) point at code.
3. Database reachable? Readiness fails when it is not.
   ```sh
   kubectl -n ledgerflow get pods -l app.kubernetes.io/component=server
   kubectl -n ledgerflow logs -l app.kubernetes.io/component=server --since=10m | grep -i -m 20 error
   ```

## Common causes

- **Bad release.** Abort and revert as above.
- **Database failover (Multi-AZ).** Connections drop for 60 to 120 seconds
  while the standby is promoted; the burn should stop on its own. Check RDS
  events: `aws rds describe-events --source-identifier ledgerflow-prod --duration 60`.
- **Database password rotated** and pods still have the old one in their
  environment. New connections fail with "password authentication failed".
  Reloader restarts the pods within about five minutes of the Secret
  changing; if it did not, `kubectl argo rollouts restart ledgerflow -n ledgerflow`.
- **Connection exhaustion** after a scale-out: HPA replicas times
  `pool_max_conns` (`externalSecrets.database.poolMaxConns`, 10 in prod) above
  the instance's `max_connections`. Check RDS `DatabaseConnections`.
- **Pods not starting after a release** with `database schema is behind this
  binary` in the logs: the migration Job did not run or failed. ledgerflow
  refuses to serve against an old schema. Check the Job and the Argo CD sync.

## Escalate

If not mitigated in 30 minutes, page the ledgerflow owning team lead.
