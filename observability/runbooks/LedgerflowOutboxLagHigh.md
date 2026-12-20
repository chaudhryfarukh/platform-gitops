# LedgerflowOutboxLagHigh

**Severity:** ticket.

## Meaning

`ledgerflow_outbox_lag_seconds`, the age of the oldest event that is neither
delivered nor abandoned, has been above 60 seconds for 10 minutes. Transfers
are being recorded; receivers hear about them late.

The lag follows the single oldest event. One event in a long backoff (retries
go up to 2 hours apart) keeps it high while everything else is delivered, so
look at the other two outbox panels before concluding delivery is slow.

## What to look at

1. Dashboard **ledgerflow**, "Outbox pending events" and "Outbox deliveries
   per second by result":
   - `delivered` steady and pending small: a few events are retrying. Find
     them in the logs (below); this is the receiver rejecting specific events.
   - `retry` high and `delivered` low: the receiver is failing or slow for
     everything. If `delivered` reaches zero, LedgerflowOutboxStalled pages.
   - pending climbing while `delivered` is steady: the dispatchers cannot keep
     up with the write rate.
2. Delivery failures in the logs. ledgerflow logs JSON; each failed attempt is
   a warning with the event, attempt count and the receiver's error:
   ```sh
   kubectl -n ledgerflow logs -l app.kubernetes.io/component=server --since=15m \
     | grep -E '"msg":"outbox (delivery failed|event abandoned)"' | tail -50
   ```
   ledgerflow retries 4xx as well as 5xx, so a receiver that returns 400 for
   one payload keeps that event retrying until it is abandoned.
3. Did our egress change? Delivery leaves through the NAT gateways and the
   NetworkPolicy only allows port 443 to public addresses. A receiver on a
   private IP or another port is blocked by design.

## Resolution

Receiver problems: tell the receiver's owner; nothing to change here.
Throughput: every replica runs a dispatcher and they share the queue
(`FOR UPDATE SKIP LOCKED`), so more replicas add delivery capacity. Raise
`autoscaling.minReplicas` in `charts/ledgerflow/values-prod.yaml` if the
backlog grows at normal load.
