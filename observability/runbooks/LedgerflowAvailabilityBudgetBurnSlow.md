# LedgerflowAvailabilityBudgetBurnSlow

**Severity:** ticket. **SLO:** 99.9% non-5xx over 30 days.

## Meaning

The 5xx ratio is above 0.3% over a day (confirmed over 2 hours), or above
0.1% over three days (confirmed over 6 hours). Nothing is on fire, but at this
rate the budget runs out before the window ends. Handle it in working hours.

## What to look at

- Dashboard **ledgerflow**, "5xx ratio" at 7 and 30 days: did it step up at a
  deploy? Compare with the promotion PRs in `gitops/envs/prod/`.
- "p95 latency by route" and the 5xx breakdown: a single route or client is
  usual for slow burns (a retry loop, one partner sending malformed requests
  that we answer with 500 instead of 4xx).
- Timeouts to the database or the webhook receiver show up as 5xx on the
  routes that call them.

## Resolution

File the cause against ledgerflow. If the budget is close to exhausted,
freeze non-urgent prod promotions until it recovers; the "Availability budget
left" panel shows how much remains.
