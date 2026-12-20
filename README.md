# platform-gitops

[![ci](https://github.com/chaudhryfarukh/platform-gitops/actions/workflows/ci.yml/badge.svg)](https://github.com/chaudhryfarukh/platform-gitops/actions/workflows/ci.yml)
[![terraform](https://github.com/chaudhryfarukh/platform-gitops/actions/workflows/terraform.yml/badge.svg)](https://github.com/chaudhryfarukh/platform-gitops/actions/workflows/terraform.yml)
[![chart](https://github.com/chaudhryfarukh/platform-gitops/actions/workflows/chart.yml/badge.svg)](https://github.com/chaudhryfarukh/platform-gitops/actions/workflows/chart.yml)

Infrastructure, delivery and operations for
[ledgerflow](https://github.com/chaudhryfarukh/ledgerflow), a Go ledger API, on AWS:
Terraform for the accounts, network, EKS and RDS; a Helm chart; Argo CD
reconciling both clusters from this repository; Argo Rollouts canaries gated
on Prometheus; SLO alerts with runbooks.

## Why this exists

ledgerflow's own repository answers "does the code work". This one answers
the questions that come after: how a release reaches production without
anyone holding cluster credentials, how a bad release is stopped by its own
metrics, where the database password lives and how it rotates, what pages
someone at 3 a.m. and what they do next, and what all of it costs. Every
piece is checked in CI without an AWS account, so the repository can be
reviewed and changed with the same confidence as application code.

## Architecture

```mermaid
flowchart LR
  subgraph gh["GitHub"]
    repo["platform-gitops"]
    actions["Actions: plan, lint, build, sign"]
  end
  ghcr["GHCR"]

  subgraph acct["AWS account per environment, me-central-1"]
    subgraph vpc["VPC across 3 AZs"]
      alb["Internal ALB"]
      subgraph eks["EKS"]
        argo["Argo CD"]
        app["ledgerflow Rollout"]
        mig["migrate Job"]
        eso["External Secrets"]
        prom["Prometheus and Alertmanager"]
      end
      rds[("RDS PostgreSQL")]
    end
    sm["Secrets Manager"]
  end

  actions -->|OIDC: plan and apply| acct
  actions -->|signed image| ghcr
  argo -->|pull| repo
  argo -->|sync| app
  argo -->|sync hook| mig
  eks -->|pull| ghcr
  alb --> app
  app --> rds
  mig --> rds
  eso -->|IRSA| sm
  prom -->|scrape /metrics| app
```

Staging and prod are separate AWS accounts with the same layout. The full
picture, including subnets, IAM roles and failure modes, is in
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Repository layout

| Path | Contents |
| --- | --- |
| [`terraform/modules`](terraform/modules) | `vpc`, `eks`, `rds-postgres`, `backup`, `waf`, `irsa`, `secrets`, `notifications`, `budget`, each with a README |
| [`terraform/environments`](terraform/environments) | `staging` and `prod` roots, S3 state with native locking |
| [`terraform/bootstrap`](terraform/bootstrap) | state bucket and GitHub OIDC roles, run once per account |
| [`charts/ledgerflow`](charts/ledgerflow) | the service chart: Deployment or Rollout, ExternalSecret, migration Job, PDB, HPA, NetworkPolicy, ServiceMonitor |
| [`gitops`](gitops) | Argo CD app of apps, pinned add-on versions and values, image tag per environment |
| [`observability`](observability) | PrometheusRule with burn-rate alerts, promtool tests, Grafana dashboard, runbooks |
| [`policies`](policies) | Kyverno admission policies (image tags and signatures, probes, resources, non-root) with CLI tests |
| [`.github/workflows`](.github/workflows) | infra CI with plan comments, chart CI, reusable build-and-sign, promotion |
| [`local`](local) | kind cluster, throwaway PostgreSQL, values for a laptop |
| [`docs`](docs) | architecture, decision records, day-2 operations, runbooks for disaster recovery and API keys |

## Quickstart

### Run the checks

Everything CI runs, except `terraform plan`, runs locally with no cloud
credentials:

```sh
make verify
```

That needs Terraform 1.10 or newer, tflint, terraform-docs, checkov, Helm 3,
kubeconform, kustomize, the kyverno CLI, promtool, Python 3 with PyYAML,
yamllint and actionlint on the `PATH`, plus network access to the Terraform registry and
GitHub for providers and CRD schemas. `make help` lists the individual
targets; `make terraform`, `make chart`, `make policies` and
`make rules-test` run one area each.

### Run ledgerflow on kind

With Docker, kind, kubectl and Helm installed and the ledgerflow repository
checked out next to this one:

```sh
make kind-up
kubectl -n ledgerflow port-forward svc/ledgerflow 8080:80 &
curl -s localhost:8080/readyz
key=$(kubectl -n ledgerflow exec deploy/ledgerflow -- /usr/local/bin/ledgerflow apikey create -actor ops:you)
curl -s localhost:8080/v1/accounts -H "Authorization: Bearer $key" \
  -H 'Idempotency-Key: demo-1' -d '{"owner":"demo","name":"Wallet","currency":"SAR"}'
make kind-down
```

`kind-up` creates a single-node cluster, builds the ledgerflow image from
`../ledgerflow` (override with `LEDGERFLOW_SRC=`) and loads it, starts a
PostgreSQL 16 pod with a generated password, and installs the chart with
`local/values-kind.yaml`. The migration Job runs as a Helm pre-install hook
before the API starts. `/v1` needs an API key, minted with the ledgerflow
CLI inside the pod as above; see
[docs/runbooks/api-keys.md](docs/runbooks/api-keys.md). Locally the chart runs as a plain Deployment with a
pre-created Secret; Rollouts, External Secrets and the ALB are EKS-only.

### Stand up an environment

1. Enable `me-central-1` in both accounts and run
   [`terraform/bootstrap`](terraform/bootstrap) once per account.
2. Create the `staging` and `prod` GitHub environments with required
   reviewers, and set the repository variable `TERRAFORM_AWS_ENABLED` to
   `true`. Until then the AWS plan and apply jobs are skipped, so a fork or a
   fresh clone has green CI without an AWS account. With the variable set,
   merging to `main` plans and applies through
   `.github/workflows/terraform.yml`.
3. Copy the `terraform output` values into `gitops/root/values-<env>.yaml`
   and `charts/ledgerflow/values-<env>.yaml`, set the webhook secret in
   Secrets Manager, and bootstrap Argo CD as described in
   [gitops/README.md](gitops/README.md).

Kubernetes upgrades, node rotation and secret rotation from then on:
[docs/operations.md](docs/operations.md).

The account IDs (`318745902163` staging, `604197385521` prod), ARNs, VPC IDs,
RDS endpoints and the `ledgerflow.example.com` domain in this repository are
illustrative values that are consistent with each other. Replace them before
applying anything.

## Releasing

A tag in ledgerflow builds a multi-arch image, attaches an SPDX SBOM, signs
it with cosign (keyless, through this repository's reusable workflow) and
opens a PR here that sets the tag and digest for staging. Merging deploys:
Argo CD runs the migration Job, then a canary at 25% and 50% with analysis
on 5xx ratio, 401 ratio and p95 latency. The Promote workflow copies the same digest to
prod in a second PR, where the canary goes 5%, 20%, 50% with tighter
thresholds. Rollback is reverting the PR. Details:
[gitops/README.md](gitops/README.md#releasing-and-promoting-ledgerflow).

## Design notes

- **EKS rather than ECS.** For one service ECS would be cheaper and simpler;
  EKS is here for metric-gated canaries, GitOps and a local equivalent.
  [ADR 0001](docs/adr/0001-eks-over-ecs.md)
- **One Argo CD per cluster.** No cluster holds credentials for another, at
  the cost of two UIs. [ADR 0002](docs/adr/0002-argo-cd.md)
- **Secrets stay in Secrets Manager.** Terraform creates empty secrets; RDS
  generates and rotates the database password; ESO renders `DATABASE_URL`
  through a namespaced store with its own IRSA role. The rotation window is a
  known gap. [ADR 0003](docs/adr/0003-secrets.md)
- **Migrations as one Job per release, not an initContainer.** It runs once,
  before the canary, and a failure stops the sync rather than crash-looping
  pods. Migrations must be backward compatible (expand, release, contract).
  [ADR 0004](docs/adr/0004-migrations.md)
- **Canary traffic split at the ALB.** Weighted target groups make a 5% step
  mean 5% of requests regardless of replica counts. The analysis filters on
  the canary's pod-template hash, so stable pods cannot mask a bad canary.
- **Admission policies check pod templates, not pods.** Kyverno rejects a
  Rollout or Job whose template breaks a rule, so the Argo CD sync fails with
  the reason. Pod creation never goes through Kyverno, which keeps scale-out
  and node rotation independent of it even though the signature check fails
  closed. The same policies run in CI against the rendered chart.
  [policies/README.md](policies/README.md)
- **Analysis with no data pauses.** A canary that received no traffic is
  inconclusive, not healthy.
- **Burn-rate alerts over threshold alerts.** Pages track how fast the error
  budget is being spent across a long and a short window, so a brief spike
  that has ended stops paging. Covered by promtool unit tests.
- **Declines are not errors.** ledgerflow labels transfers `completed`,
  `declined`, `invalid`, `replayed` or `error`. Only `error` (a 5xx) counts
  against the SLO or pages; a declined payment is the ledger working.
- **Webhook delivery is paged on stopping, not on lag.** Lag follows the
  oldest undelivered event, which one event in a long backoff keeps high
  while everything else flows. The page needs pending events and no
  successful delivery for 15 minutes.
- **Add-on versions are pinned and rendered in CI.** The `addons` job renders
  every upstream chart with this repository's values and validates the output,
  so a values typo fails a PR rather than a sync.
- **Cost.** Rough monthly estimate and the trade-offs it drove (NAT per AZ,
  no interface endpoints, Spot in staging only):
  [ADR 0005](docs/adr/0005-cost.md). Region choice and the recovery option
  in `eu-west-2`: [ADR 0006](docs/adr/0006-region.md).
- **Two kinds of backup, on purpose.** RDS automated backups give
  point-in-time recovery; AWS Backup keeps daily and monthly points in a
  locked vault that outlives the instance. With `dr_region` set, both reach
  `eu-west-2` under keys created there. Staging does this today; prod waits
  on the residency question. RPO and RTO targets and the restore procedure:
  [ADR 0007](docs/adr/0007-backups-and-dr.md),
  [docs/runbooks/disaster-recovery.md](docs/runbooks/disaster-recovery.md).

## Known limitations

- `terraform plan` and `apply` need the two AWS accounts; CI covers them, but
  local checks stop at `validate`, tflint, checkov and module tests against
  a mocked provider, which check the modules' logic but not what AWS accepts.
- ledgerflow connects to PostgreSQL as the RDS master user, and with
  `sslmode=require`, which encrypts but does not verify the server
  certificate.
- After RDS rotates the master password, new connections fail for up to the
  ESO refresh interval (five minutes) plus a pod restart.
- There is no node autoscaler. The HPA can only scale into existing node
  capacity; the node groups are sized by hand.
- Image signature verification depends on GHCR and the public Sigstore
  instance being reachable from the cluster. While they are not, deploys of
  new ledgerflow digests are rejected; running pods are unaffected.
- `ct install` on kind covers the plain Deployment path only. The Rollout,
  ExternalSecret, ServiceMonitor and VPA paths need CRDs and AWS; CI renders
  them and checks schemas and admission policies, not runtime behaviour.
- The latency SLO counts requests under 250 ms using the histogram's
  `0.25` bucket, so ledgerflow must keep that bucket boundary.
- The NetworkPolicy allows ingress from the whole VPC CIDR because ALB target
  IPs come from the private subnets; it does not narrow to the ALB itself.
- Staging and prod run ledgerflow's `gateway` auth mode until every client
  has an API key: until the switch, anything that can reach the internal ALB
  can write under any `X-Actor`, as with ledgerflow 0.1.
- WAF blocks are logged but nothing alerts on them, so a managed rule that
  starts rejecting legitimate requests shows up first as 403s at clients.
- Prod has no copy of its data outside `me-central-1` until the residency
  question in ADR 0006 is answered; a regional outage means waiting for the
  region. Where cross-region copies exist (staging), the recovery environment
  in `eu-west-2` is an outline in the runbook, not code, and no restore
  drill has been logged yet.

## Roadmap

- In ledgerflow: a bound on in-flight requests, and a readiness check that
  does not wait for a pool connection (see "Overload" in
  [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md#overload)); signing webhooks
  with two keys during a rotation, so receivers need not accept both.
- A reminder when a cluster's Kubernetes minor nears the end of standard
  support or its nodes fall behind the newest AMI release; until then the
  [day-2 operations guide](docs/operations.md) relies on someone checking.
- Karpenter for node provisioning and Spot diversification.
- A least-privilege database role for the application, using IAM
  authentication, and `sslmode=verify-full` with the RDS CA bundle.
- Renovate for chart and image versions alongside Dependabot for actions.
- SSO for Argo CD and Grafana through the organisation's identity provider.
- Turn on `dr_region` for prod once data residency allows it, and add a
  `prod-euw2` environment to restore into.
- Scheduled restore tests with AWS Backup restore testing, replacing the
  manual monthly drill.

## License

[MIT](LICENSE)
