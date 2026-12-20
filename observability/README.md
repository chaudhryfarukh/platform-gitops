# observability

Alerting rules, the Grafana dashboard and runbooks for ledgerflow. Deployed by
the `observability` Argo CD Application (kustomize) into `monitoring`.

| Alert | Severity | Fires when |
| --- | --- | --- |
| [LedgerflowAvailabilityBudgetBurnFast](runbooks/LedgerflowAvailabilityBudgetBurnFast.md) | page | 5xx burn rate above 14.4 (1h and 5m) or 6 (6h and 30m) against 99.9% |
| [LedgerflowAvailabilityBudgetBurnSlow](runbooks/LedgerflowAvailabilityBudgetBurnSlow.md) | ticket | burn rate above 3 (1d and 2h) or 1 (3d and 6h) |
| [LedgerflowLatencyBudgetBurnFast](runbooks/LedgerflowLatencyBudgetBurnFast.md) | page | same windows against "99% under 250 ms" |
| [LedgerflowLatencyBudgetBurnSlow](runbooks/LedgerflowLatencyBudgetBurnSlow.md) | ticket | same windows against "99% under 250 ms" |
| [LedgerflowOutboxLagHigh](runbooks/LedgerflowOutboxLagHigh.md) | ticket | oldest undelivered webhook older than 60 s for 10 min |
| [LedgerflowOutboxStalled](runbooks/LedgerflowOutboxStalled.md) | page | events pending and none delivered for 15 min |
| [LedgerflowOutboxEventsAbandoned](runbooks/LedgerflowOutboxEventsAbandoned.md) | ticket | an event used up its 20 delivery attempts |
| [LedgerflowTransferErrors](runbooks/LedgerflowTransferErrors.md) | page | over 2% of money-moving operations end in `status="error"` for 5 min |
| [LedgerflowClientsUnauthorized](runbooks/LedgerflowClientsUnauthorized.md) | ticket | over 5% of `/v1` requests answered 401 for 15 min |
| [LedgerflowClientsRateLimited](runbooks/LedgerflowClientsRateLimited.md) | ticket | over 5% of `/v1` requests answered 429 for 30 min |
| [LedgerflowPodRestarting](runbooks/LedgerflowPodRestarting.md) | ticket | more than 3 restarts in 30 min |
| [LedgerflowMetricsAbsent](runbooks/LedgerflowMetricsAbsent.md) | page | no healthy scrape target for 10 min (the SLO alerts are blind) |

Pages go to PagerDuty and Slack, tickets to Slack (see
`gitops/platform/kube-prometheus-stack/values.yaml`). A firing burn-rate page
inhibits the ticket for the same SLO, and the outbox stall page inhibits the
lag ticket; no other alert inhibits another.

## Metrics used

All from ledgerflow's `/metrics` (`internal/metrics` in its repository):

| Metric | Labels | Used for |
| --- | --- | --- |
| `ledgerflow_http_request_duration_seconds` | `method`, `route`, `code` | both SLOs, client tickets, canary analysis |
| `ledgerflow_transfers_total` | `kind`, `status` | transfer error alert, outcome panel |
| `ledgerflow_outbox_lag_seconds` | | lag ticket |
| `ledgerflow_outbox_pending_events` | | stalled page |
| `ledgerflow_outbox_deliveries_total` | `result` | stalled page, abandoned ticket |

`route` is the ServeMux pattern with its method (`POST /v1/transfers`), so the
probe and scrape exclusions match `GET /(healthz|readyz|metrics)`. Of the
transfer statuses only `error` is a failure: `declined` and `invalid` are the
ledger refusing a request, `replayed` is an idempotent retry. Likewise 401
(no valid API key) and 429 (per-key rate limit) are good requests for the
SLO; the two client tickets watch them instead, since a caller that gets
only those is not served even though ledgerflow is healthy. The latency SLI
needs the histogram's `0.25` bucket, which ledgerflow defines explicitly.

Window ratios are computed from 5-minute recorded rates with `sum_over_time`,
which keeps them request-weighted without re-reading days of raw samples on
every evaluation.

## Tests

`tests/ledgerflow.test.yaml` is a promtool unit test suite: healthy traffic
(including failing health checks and declined transfers, which must not
count), a fast burn, a slow burn that tickets without paging, a spike that has
ended and must stop paging even though the 1h window is still bad, a latency
burn, outbox lag that tickets without paging while deliveries continue,
delivery stopping, transfer server errors next to declines, abandoned events
(including the first one, before the counter series exists), 401s and 429s
that stay quiet when occasional or brief and ticket when sustained (without
touching the availability budget), a crash loop, and lost scraping.

```sh
make rules-test
```

The PrometheusRule manifest is the source of truth; `scripts/extract-rules.py`
writes its `spec` to `build/` as a plain rule file for promtool.
