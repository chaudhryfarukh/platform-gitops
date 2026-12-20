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
| [LedgerflowOutboxStalled](runbooks/LedgerflowOutboxStalled.md) | page | older than 15 min for 5 min |
| [LedgerflowPodRestarting](runbooks/LedgerflowPodRestarting.md) | ticket | more than 3 restarts in 30 min |
| [LedgerflowMetricsAbsent](runbooks/LedgerflowMetricsAbsent.md) | page | no healthy scrape target for 10 min (the SLO alerts are blind) |

Pages go to PagerDuty and Slack, tickets to Slack (see
`gitops/platform/kube-prometheus-stack/values.yaml`). A firing page inhibits
the ticket for the same SLO.

Window ratios are computed from 5-minute recorded rates with `sum_over_time`,
which keeps them request-weighted without re-reading days of raw samples on
every evaluation.

## Tests

`tests/ledgerflow.test.yaml` is a promtool unit test suite: healthy traffic
(including failing health checks, which must not count), a fast burn, a slow
burn that tickets without paging, a spike that has ended and must stop paging
even though the 1h window is still bad, a latency burn, outbox lag escalating,
a crash loop, and lost scraping.

```sh
make rules-test
```

The PrometheusRule manifest is the source of truth; `scripts/extract-rules.py`
writes its `spec` to `build/` as a plain rule file for promtool.
