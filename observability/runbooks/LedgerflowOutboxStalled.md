# LedgerflowOutboxStalled

**Severity:** page.

## Meaning

Outbox events are waiting (`ledgerflow_outbox_pending_events` above zero) and
no event has been delivered for 15 minutes
(`ledgerflow_outbox_deliveries_total{result="delivered"}` flat). Receivers
relying on webhooks to release funds or update balances are falling behind.
Transfers themselves are unaffected: events are committed with them and will
be delivered once the cause is fixed.

## First five minutes

1. Real stall or a quiet hour? With little traffic, one event in backoff also
   matches this alert. On the dashboard, if "Outbox pending events" is one or
   two and "retry" shows only occasional attempts, treat it as
   [LedgerflowOutboxLagHigh](LedgerflowOutboxLagHigh.md) and downgrade.
2. Are any ledgerflow pods ready? Every replica runs a dispatcher; with none
   ready this is part of a bigger outage, so follow
   [LedgerflowAvailabilityBudgetBurnFast](LedgerflowAvailabilityBudgetBurnFast.md).
3. What does every attempt fail with?
   ```sh
   kubectl -n ledgerflow logs -l app.kubernetes.io/component=server --since=20m \
     | grep -E '"msg":"outbox (delivery failed|batch failed)"' | tail -50
   ```
   - 401 or 403 from the receiver: signature rejected. The secret in
     `ledgerflow/prod/webhook` differs from the one the receiver verifies
     against. ledgerflow signs with a single secret, so a rotation has to be
     ordered: the receiver accepts the new secret first, then it changes here.
   - DNS, connection or TLS errors: NAT gateways, or the NetworkPolicy egress
     rule (`kubectl -n ledgerflow get networkpolicy ledgerflow -o yaml`).
   - Timeouts: each delivery has 10 seconds; the receiver is overloaded.
   - `outbox batch failed`: the dispatcher's own database transaction is
     failing; check RDS.
4. Did the receiver URL change? `WEBHOOK_URL` comes from `config.webhookUrl`
   in `charts/ledgerflow/values-prod.yaml`.

## After the cause is fixed

Retries continue on their own with backoff (up to 2 hours between attempts),
so the backlog can take a while to clear. Events that ran out of attempts in
the meantime need redelivery; see
[LedgerflowOutboxEventsAbandoned](LedgerflowOutboxEventsAbandoned.md). Do not
delete outbox rows by hand.

## Escalate

Page the ledgerflow owning team; communication with receivers goes through
them.
