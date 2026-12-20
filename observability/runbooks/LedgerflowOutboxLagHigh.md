# LedgerflowOutboxLagHigh

**Severity:** ticket.

## Meaning

`ledgerflow_outbox_lag_seconds`, the age of the oldest event not yet delivered
as a webhook, has been above 60 seconds for 10 minutes. Transfers are being
recorded; partners just hear about them late.

## What to look at

1. Is the receiver slow or failing? ledgerflow logs delivery attempts:
   ```sh
   kubectl -n ledgerflow logs -l app.kubernetes.io/component=server --since=15m | grep -i webhook | tail -50
   ```
   4xx/5xx or timeouts from the receiver mean the problem is on their side;
   the outbox retries with backoff, so lag grows until they recover.
2. Did our egress change? Delivery leaves through the NAT gateways; the
   NetworkPolicy only allows port 443 to public addresses. A receiver on a
   private IP or a non-443 port is blocked by design.
3. Is traffic simply higher than delivery throughput? Compare
   "Transfers per second" with the lag curve: steadily rising lag under
   steady load means the dispatcher cannot keep up.

## Resolution

Receiver problems: tell the partner, nothing to change here. Throughput:
more replicas help only if the dispatcher parallelises across pods; check
with the ledgerflow team before scaling.
