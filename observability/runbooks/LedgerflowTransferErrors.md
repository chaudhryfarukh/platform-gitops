# LedgerflowTransferErrors

**Severity:** page.

## Meaning

More than 2% of money-moving operations (deposits, withdrawals, transfers,
holds, captures, voids, reversals, refunds) ended in `status="error"` over 10
minutes, with at least five errors. `error` means ledgerflow failed on its
side and answered 5xx. The transaction was rolled back, so no money moved, and
a retry with the same `Idempotency-Key` is safe.

`declined` (409 or 422: insufficient funds, a risk limit) and `invalid` (other
4xx) are not counted. They are the ledger doing its job; a jump in declines is
a question for the business, not an incident.

Writes are a small share of requests, so this can fire while the availability
SLO still looks healthy.

## First five minutes

1. Rollout in progress? Abort it as in
   [LedgerflowAvailabilityBudgetBurnFast](LedgerflowAvailabilityBudgetBurnFast.md).
2. Which operations? Dashboard "Transfers per second by outcome", or:
   ```promql
   sum by (kind) (rate(ledgerflow_transfers_total{namespace="ledgerflow",status="error"}[5m]))
   ```
3. 503 or 500? ledgerflow logs one JSON line per request, at ERROR level
   for 5xx, and a separate `request failed` line with the cause for
   unexpected errors:
   ```sh
   kubectl -n ledgerflow logs -l app.kubernetes.io/component=server --since=15m \
     | grep -E '"msg":"(request failed|panic)"|"status":50[0-9]' | tail -50
   ```
   - 503 with no `request failed` line: ledgerflow hit its `lock_timeout`
     (5 s), `statement_timeout` (10 s) or the request deadline and told the
     client to retry. Lock contention on hot rows (each currency's settlement
     account for deposits and withdrawals) or a slow database; see the RDS
     lock-wait and slow-query logs.
   - 500 with `request failed`: the `err` field names the cause. Connection
     errors mean failover, a rotated password or pool exhaustion; see the
     availability runbook. Anything else is a ledgerflow bug.

## Escalate

If not mitigated in 30 minutes, page the ledgerflow owning team lead.
