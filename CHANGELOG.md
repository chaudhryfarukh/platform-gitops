# Changelog

All notable changes to this repository. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
the `charts/ledgerflow` chart, which uses [Semantic Versioning](https://semver.org/).

## [0.2.0] - 2026-12-20

Deploys ledgerflow 0.2.0. The image itself arrives as usual through
ledgerflow's release pull request; nothing here moves the running tag.

### Added

- Kyverno 1.20 as an admission controller, with five policies and CLI
  tests: no `:latest` or untagged images anywhere, and in ledgerflow's
  namespace probes, CPU and memory requests with a memory limit, a non-root
  user, and images pinned by digest and signed by this repository's build
  workflow. Policies match controllers, not pods, so a bad template fails the
  Argo CD sync and pod scheduling never waits on Kyverno.
- CI runs the policy tests, checks every rendered ledgerflow manifest and
  every add-on against them, and installs the chart on a kind cluster with
  `ct install`, including a `helm test` hook that checks `/readyz`.
- `budget` and `notifications` modules: a monthly cost budget per account
  with email alerts at 80% and 100% actual and 100% forecast, through a
  KMS-encrypted SNS topic.
- OpenCost for cost per namespace and workload, reading from the existing
  Prometheus.
- `backup` module: AWS Backup vault with a governance-mode lock, daily
  (35 days) and monthly (365 days) points of the RDS instance, copies to a
  second region when `dr_region` is set, and failed-job notifications.
- RDS automated backups replicated to `dr_region`, under a KMS key created in
  that region. Staging copies to `eu-west-2`; prod waits on the data
  residency question in ADR 0006.
- ADR 0007 with RPO and RTO per failure, and a disaster recovery runbook with
  restore steps, post-restore checks and a drill checklist.
- `waf` module: a regional WAF web ACL on the ALB with a per-IP rate limit
  answered in ledgerflow's error format, two AWS managed rule groups, and
  logs of blocked and counted requests with the `Authorization` header
  redacted.
- Offline `terraform test` suites for the `backup`, `waf` and `eks` modules
  against a mocked provider, run by `make tf-test` and in CI.
- PriorityClasses `platform-critical` (Prometheus, Alertmanager) and
  `business-critical` (ledgerflow and its migration Job).
- The VPA recommender, and a VerticalPodAutoscaler for ledgerflow in
  recommendation-only mode.
- Chart values for ledgerflow 0.2: `config.authMode` (`apikey` or
  `gateway`), `config.rateLimit`, `config.settlementShards`,
  `config.riskLimitsJson` (validated at render time and mounted from a
  ConfigMap), `config.tracing` for OTLP/HTTP export, and
  `networkPolicy.extraEgress` to reach a collector.
- Canary analysis fails a canary when more than
  `rollout.analysis.maxUnauthorizedRate` (5%) of its requests get 401.
- Ticket alerts `LedgerflowClientsUnauthorized` and
  `LedgerflowClientsRateLimited`, with runbooks and promtool tests.
- `node_release_version` to pin the node AMI release, so node rotation is a
  reviewed change.
- An API keys runbook (issue, rotate, revoke, and the move from 0.1) and a
  day-2 operations guide for Kubernetes upgrades, node rotation and secret
  rotation.

### Changed

- Every object the chart renders carries `metadata.namespace`.
- Staging and prod set `config.authMode: gateway`, which keeps ledgerflow
  0.1's behaviour until every client has a key.
- Kyverno's admission controller runs at `system-cluster-critical`.
- The RDS KMS key has a 30-day deletion window.
- `charts/ledgerflow/ci/rollout-values.yaml` moved to
  `charts/ledgerflow/render/`, so `ct install` does not try to install the
  Rollout path on kind.

### Fixed

- Node instances, their root volumes, EBS volumes from PVCs and the ALBs
  now carry the cost allocation tags; provider `default_tags` never reached
  them.
- A Kubernetes upgrade now moves node groups and the core add-ons with the
  control plane. Before, raising `kubernetes_version` upgraded the control
  plane only.
- Admission policies no longer error on the `initContainers: null` that Helm
  renders for an empty list.

### Upgrade notes

- The first plan after this release updates the core add-ons to the EKS
  default version for the cluster's minor, and adds the backup, WAF, budget
  and notification resources.
- Confirm the SNS email subscription for each address in
  `alert_email_endpoints`; AWS sends nothing until it is confirmed.
- Activate the `Project`, `Environment` and `CostCenter` cost allocation tags
  in the organisation's management account (ADR 0005).
- Replace the illustrative web ACL ARN in the ingress annotation in
  `charts/ledgerflow/values-<env>.yaml` with `terraform output
  waf_web_acl_arn`.
- Moving an environment to API keys is a separate, later change:
  [docs/runbooks/api-keys.md](docs/runbooks/api-keys.md).

## [0.1.0] - 2026-12-20

First version: VPC, EKS, RDS and secrets modules with staging and prod
roots, GitHub OIDC for CI, the ledgerflow chart with canary releases through
Argo Rollouts, Argo CD app of apps with pinned add-ons, burn-rate alerts with
promtool tests, and a kind setup for local use.

[0.2.0]: https://github.com/chaudhryfarukh/platform-gitops/compare/5f3c4e4...v0.2.0
[0.1.0]: https://github.com/chaudhryfarukh/platform-gitops/tree/5f3c4e4
