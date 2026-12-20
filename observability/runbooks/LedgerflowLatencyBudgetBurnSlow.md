# LedgerflowLatencyBudgetBurnSlow

**Severity:** ticket. **SLO:** 99% of requests within 250 ms over 30 days.

## Meaning

Requests over 250 ms are above 3% for a day or above 1% for three days. The
service works, but it is slower than promised and the budget will not last
the month.

## What to look at

- "p95 latency by route": usually one route regressed in a release, or a
  query plan changed as a table grew.
- RDS Performance Insights (top SQL by wait) for the same period.
- Whether the change lines up with a promotion in `gitops/envs/prod/`.

## Resolution

Ticket for ledgerflow with the route, the release and the query if found.
Consider an index or a query change before scaling the instance; scaling
hides the regression and costs money every month.
