# LedgerflowOutboxStalled

**Severity:** page.

## Meaning

The oldest undelivered outbox event is more than 15 minutes old. Webhook
delivery has effectively stopped. Partners relying on webhooks to release
funds or update balances are now out of date.

## First five minutes

1. Are any ledgerflow pods ready? If none are, this is part of a bigger
   outage; follow
   [LedgerflowAvailabilityBudgetBurnFast](LedgerflowAvailabilityBudgetBurnFast.md).
2. Is the dispatcher erroring on every event? Look for one repeating error:
   ```sh
   kubectl -n ledgerflow logs -l app.kubernetes.io/component=server --since=20m | grep -i -m 50 outbox
   ```
   - `signature`/`secret` errors: `WEBHOOK_SECRET` missing or wrong. Check the
     ExternalSecret: `kubectl -n ledgerflow get externalsecret ledgerflow`.
   - DNS or connection errors: check NAT gateways and the NetworkPolicy egress
     rule (`kubectl -n ledgerflow get networkpolicy ledgerflow -o yaml`).
   - A single poison event retried forever: needs a ledgerflow fix or a
     manual skip by the owning team. Do not delete outbox rows by hand.
3. Did the receiver URL change? `WEBHOOK_URL` comes from
   `charts/ledgerflow/values-prod.yaml`.

## Escalate

Page the ledgerflow owning team; partner-facing comms go through them.
