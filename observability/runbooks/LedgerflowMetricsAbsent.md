# LedgerflowMetricsAbsent

**Severity:** page.

## Meaning

Prometheus has had no healthy `job="ledgerflow"` target for 10 minutes. Every
SLO alert depends on these metrics, so ledgerflow is currently unmonitored. It
may be completely down, or only the scraping may be broken.

## First five minutes

1. Is ledgerflow serving at all? Check pods and the ALB target group:
   ```sh
   kubectl -n ledgerflow get pods,svc,endpoints
   ```
   If nothing is running, treat it as an outage
   ([LedgerflowAvailabilityBudgetBurnFast](LedgerflowAvailabilityBudgetBurnFast.md)).
2. If pods are fine, check the scrape path:
   - Prometheus UI, Status, Targets: look for `serviceMonitor/ledgerflow/ledgerflow`.
     Missing entirely means the ServiceMonitor or its Service label
     (`ledgerflow.io/service-role: root`) changed.
   - Present but down with "connection refused" or a timeout: NetworkPolicy.
     The chart allows the `monitoring` namespace on the `http` port.
3. Is Prometheus itself healthy? `kubectl -n monitoring get pods`.

## Resolution

Restore scraping first, then look at what the SLO panels show for the gap.
