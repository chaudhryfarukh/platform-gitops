# ledgerflow chart

Deploys the [ledgerflow](https://github.com/chaudhryfarukh/ledgerflow) API. The same
chart serves a laptop kind cluster (plain Deployment, pre-created Secret) and
EKS (Argo Rollouts canary, External Secrets, ALB, ServiceMonitor); the
difference is entirely in values.

| Concern | Default | Staging / prod |
| --- | --- | --- |
| Workload | Deployment, `maxUnavailable: 0` | Argo Rollouts canary with background analysis |
| Secrets | `existingSecret` | `ExternalSecret` from Secrets Manager via a namespace-scoped `SecretStore` and IRSA |
| Callers | API keys (`config.authMode: apikey`) | `gateway` until every client has a key, see [docs/runbooks/api-keys.md](../../docs/runbooks/api-keys.md) |
| Migrations | Helm `pre-install,pre-upgrade` hook Job | Argo CD `Sync` hook Job in wave -1 |
| Traffic | ClusterIP | internal ALB, weighted target groups during canaries |
| Scaling | fixed replicas | HPA on CPU, fast up, slow down; VPA recommendations only |
| Scheduling | cluster default priority | `business-critical` PriorityClass |
| Isolation | none | default-deny NetworkPolicy plus DNS, database subnets, Prometheus, HTTPS egress |

`values.schema.json` rejects unknown keys, insecure security contexts
(`readOnlyRootFilesystem: false`, privilege escalation), non-HTTPS webhook
URLs and a half-configured `externalSecrets` block, so most mistakes fail at
`helm template` time rather than in the cluster.

## Things that are easy to get wrong

- **Migration Job labels.** The Job shares the base labels (so NetworkPolicy
  egress applies to it) but not `app.kubernetes.io/component: server`, which
  every Service, the PDB, the HPA target and the topology spread select on.
  Otherwise a running migration pod would receive traffic.
- **Migration Job service account.** It runs as the namespace default account
  because, under plain Helm, a pre-install hook runs before the chart's own
  ServiceAccount exists.
- **ServiceMonitor.** Rollouts adds `-canary` and `-stable` Services that
  select the same pods; only the root Service is scraped. The
  `rollouts-pod-template-hash` pod label is copied onto every series so the
  AnalysisTemplate can query the canary ReplicaSet alone.
- **Topology spread** uses `matchLabelKeys` with the right hash label for the
  workload kind (each revision spreads on its own) and
  `nodeTaintsPolicy: Honor` (an unreachable AZ is not counted as a domain).
- **Inconclusive analysis.** With no canary traffic the queries return an
  empty vector; neither condition matches and the rollout pauses instead of
  promoting something nobody exercised. Probe and scrape routes
  (`GET /healthz`, `GET /readyz`, `GET /metrics`; ledgerflow labels requests
  with the mux pattern, method included) are excluded so they cannot make an
  idle canary look busy and healthy.
- **401s fail a canary.** Besides 5xx ratio and p95 latency, the analysis
  checks the canary's share of 401 answers. A release that rejects its
  callers is fast and raises no 5xx, so the other two checks would promote
  it.
- **Webhook settings come in pairs.** ledgerflow refuses to start with
  `WEBHOOK_URL` and no `WEBHOOK_SECRET`. The chart sets both only when
  `config.webhookUrl` is set, and the schema then requires the webhook secret
  name for External Secrets. With `existingSecret`, the Secret needs a
  `WEBHOOK_SECRET` key or the pod fails at creation.
- **Migrations before serve.** `ledgerflow serve` exits if the schema is
  behind the binary, so a skipped migration shows up as a failed start, never
  as a half-working pod. `migrate` takes a Postgres advisory lock, so a
  re-run Job or a manual run alongside it is safe.
- **Connection pool.** `externalSecrets.database.poolMaxConns` becomes
  `pool_max_conns` in `DATABASE_URL`. Keep HPA `maxReplicas` times this well
  under the RDS instance's `max_connections`.
- **Rate limits are per replica.** `config.rateLimit.rps` is enforced in each
  pod's memory, so a key's effective limit is that times the ready replicas,
  and it rises when the HPA scales out.
- **Risk limits are a JSON string.** `config.riskLimitsJson` is passed through
  verbatim into a ConfigMap and mounted as `RISK_LIMITS_FILE`. YAML would not
  do: Helm deletes keys set to null, and null is how the file disables a
  currency. A checksum annotation restarts the pods when it changes, since
  ledgerflow reads the file once.
- **Tracing needs egress.** With `config.tracing.endpoint` set and the
  NetworkPolicy on, add the collector to `networkPolicy.extraEgress`, or spans
  are dropped. The schema rejects `OTEL_EXPORTER_OTLP_PROTOCOL=grpc`, which
  ledgerflow would refuse at start.

## Values

See [`values.yaml`](values.yaml) (commented) and the environment files
[`values-staging.yaml`](values-staging.yaml) and
[`values-prod.yaml`](values-prod.yaml). Image tag and digest are deliberately
absent from both; they come from `gitops/envs/<env>/ledgerflow.yaml`.

```sh
helm lint charts/ledgerflow -f charts/ledgerflow/values-prod.yaml
helm template ledgerflow charts/ledgerflow -n ledgerflow -f charts/ledgerflow/values-prod.yaml
```

## Testing

- `ci/default-values.yaml` is what `ct install` puts on a kind cluster in CI:
  ledgerflow built from source at a pinned commit, PostgreSQL from
  `local/postgres.yaml`, the migration hook, then `helm test`
  (`templates/tests/readyz.yaml`), which asks `/readyz` through the Service.
- `render/rollout-values.yaml` turns on everything that needs CRDs or AWS
  (Rollout, ExternalSecret, ServiceMonitor, Ingress, VPA). It is linted,
  rendered, validated with kubeconform and checked against the admission
  policies, but not installed: it lives outside `ci/` so `ct install` skips it.
- Argo CD does not run Helm test hooks, so the test Pod never appears in the
  EKS clusters.
