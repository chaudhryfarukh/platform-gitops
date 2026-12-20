# Architecture

This repository runs one Go service, ledgerflow, on AWS: a ledger API that
records transfers in PostgreSQL and delivers webhooks from an outbox table.
Staging and prod have the same shape and differ only in size, redundancy and
how much of the network is reachable from outside.

## Infrastructure

Each environment lives in its own AWS account (staging `318745902163`, prod
`604197385521`) in `me-central-1`, built by `terraform/environments/<env>`
from the modules in `terraform/modules`. Account IDs, ARNs and the
`ledgerflow.example.com` domain in this repository are illustrative; see the
top-level README for where to change them.

```mermaid
flowchart TB
  dev["Engineers via SSO and VPN"]
  gh["GitHub: platform-gitops and ledgerflow repos"]
  ghcr["GHCR: signed images and SBOM attestations"]
  receivers["Webhook receivers"]

  subgraph aws["AWS account per environment, me-central-1"]
    direction TB
    cp["EKS control plane, private endpoint in prod"]
    sm["Secrets Manager"]
    kms["KMS keys: EKS secrets, RDS, Secrets Manager, flow logs"]
    cw["CloudWatch Logs: control plane, RDS, VPC flow logs"]

    subgraph vpc["VPC 10.40.0.0/16 prod, 10.30.0.0/16 staging"]
      direction TB
      subgraph public["Public subnets, one /24 per AZ"]
        nat["NAT gateway per AZ, one in staging"]
      end
      subgraph private["Private subnets, one /19 per AZ"]
        alb["Internal ALB from the AWS Load Balancer Controller"]
        subgraph eks["EKS managed node group across 3 AZs"]
          app["ledgerflow Rollout: stable and canary ReplicaSets"]
          job["Migration Job, one per release"]
          argo["Argo CD and Argo Rollouts"]
          eso["External Secrets Operator"]
          prom["Prometheus, Alertmanager, Grafana"]
        end
      end
      subgraph db["Database subnets, one /24 per AZ, no internet route"]
        rds[("RDS PostgreSQL 16, Multi-AZ in prod")]
      end
    end
  end

  dev -->|api.ledgerflow.example.com| alb
  dev -->|kubectl via access entries| cp
  alb -->|weighted target groups| app
  app -->|TLS 5432| rds
  job -->|TLS 5432| rds
  app -->|HTTPS| nat
  nat --> receivers
  eso -->|IRSA: GetSecretValue| sm
  sm -.-> kms
  rds -.-> kms
  argo -->|pulls manifests| gh
  eks -->|pulls images| ghcr
  prom -->|scrapes /metrics| app
  argo -->|analysis queries| prom
  cp --> eks
  vpc -.-> cw
```

### Network

| Tier | Prod CIDRs | Default route | Holds |
| --- | --- | --- | --- |
| public | `10.40.128.0/24`, `10.40.129.0/24`, `10.40.130.0/24` | internet gateway | NAT gateways only; nothing in the cluster is internet-facing |
| private | `10.40.0.0/19`, `10.40.32.0/19`, `10.40.64.0/19` | NAT in the same AZ | nodes, pods (VPC CNI with prefix delegation), the internal ALB |
| database | `10.40.144.0/24`, `10.40.145.0/24`, `10.40.146.0/24` | none | RDS primary and standby |

Staging uses the same layout in `10.30.0.0/16`. The two ranges do not overlap,
so the VPCs can be peered or attached to a transit gateway later without
renumbering.

The private subnets are /19s because the VPC CNI gives every pod a VPC
address, and prefix delegation reserves /28 blocks per node, which uses
addresses faster than the pod count suggests. The database subnets have no
default route at all, so a misconfigured security group still cannot make RDS
reach the internet.

An S3 gateway endpoint keeps S3 traffic (image layers from S3-backed
registries, Terraform state) off the NAT gateways at no charge. Interface
endpoints for ECR, STS, Secrets Manager and CloudWatch were left out on cost;
see [ADR 0005](adr/0005-cost.md).

### Identity

Nothing in the cluster holds a long-lived AWS key. Every AWS call from a pod
goes through IRSA, and every role trusts exactly one service account.

| Role | Assumed by | Allowed |
| --- | --- | --- |
| `ledgerflow-<env>-app-secrets` | `ledgerflow/ledgerflow-secrets`, used only by the namespaced `SecretStore` | read the RDS master secret and `ledgerflow/<env>/webhook`; decrypt through Secrets Manager only |
| `ledgerflow-<env>-platform-secrets` | `external-secrets/platform-secrets` | read `platform/<env>/*` (Grafana admin, Alertmanager receivers) |
| `ledgerflow-<env>-aws-load-balancer-controller` | `kube-system/aws-load-balancer-controller` | the upstream controller policy, pinned to the chart version |
| VPC CNI and EBS CSI roles | their add-on service accounts | AWS managed policies |
| `platform-gitops-plan` | GitHub OIDC, `pull_request` events on this repository | read-only plus state locking; secret values explicitly denied |
| `platform-gitops-apply` | GitHub OIDC, jobs in the `staging` or `prod` GitHub environment | administrator, gated by the environment's required reviewers |

The ledgerflow pods run under a service account with no IAM role and no
mounted token. People reach the API server through EKS access entries for
their SSO permission set; the cluster creator gets no implicit admin.

## Delivery

```mermaid
flowchart LR
  tag["Tag push in ledgerflow"] --> build["build-sign-image.yml: buildx, syft, cosign"]
  build --> ghcr["Image digest in GHCR"]
  build --> prS["PR: envs/staging/ledgerflow.yaml"]
  prS -->|merge| argoS["Argo CD, staging"]
  argoS --> migS["Migration Job"] --> canS["Canary 25% then 50%"]
  canS -->|promote workflow| prP["PR: envs/prod/ledgerflow.yaml, same digest"]
  prP -->|CODEOWNERS review| argoP["Argo CD, prod"]
  argoP --> migP["Migration Job"] --> canP["Canary 5%, 20%, 50%"]
```

Each cluster runs its own Argo CD, which reconciles everything in it from this
repository: add-ons, the ledgerflow chart, alert rules and dashboards. CI never
holds cluster credentials. Sync-wave order, promotion and rollback are in
[gitops/README.md](../gitops/README.md).

Infrastructure changes follow the same review path: `terraform.yml` posts a
plan per environment as a PR comment using the read-only role, then after
merge applies to staging and waits for approval on the `prod` environment.

## Runtime behaviour

**Rollout.** ledgerflow runs as an Argo Rollouts `Rollout`. The ALB has
weighted target groups for the stable and canary Services, so a 5% step sends
5% of requests whatever the replica counts are. An `AnalysisRun` queries
Prometheus from the first step: 5xx ratio, 401 ratio and p95 latency for
pods of the canary's pod-template hash only. The 401 check is there because
a release that rejects its callers answers quickly and without 5xx. A failed measurement aborts the rollout; an
empty result counts as inconclusive, which pauses it rather than promoting.

**Scaling and disruption.** The HPA scales on CPU, 3 to 9 replicas in prod and
2 to 4 in staging. Pods spread across zones with `DoNotSchedule`, and a PDB
lets node drains and EKS upgrades take one pod at a time. A `preStop` sleep
keeps each pod serving until the ALB has deregistered it. A
VerticalPodAutoscaler in `Off` mode recommends requests without applying
them; since the HPA scales on CPU as a share of the request, changing the
request is a reviewed values change, not something a controller does.

**Priority.** There is no node autoscaler, so on full nodes the scheduler
has to choose. ledgerflow pods and the migration Job run as
`business-critical` and may preempt tooling at the default priority
(OpenCost, the VPA recommender, Grafana). Prometheus and Alertmanager run as
`platform-critical`, above ledgerflow, because alerts and canary analysis
depend on them. The Kyverno admission controller uses the built-in
`system-cluster-critical`; it syncs before the chart that defines the other
two classes.

**Isolation.** The namespace enforces the `restricted` Pod Security Standard.
A default-deny NetworkPolicy allows ingress from the VPC (the ALB) and the
monitoring namespace, and egress to DNS, the database subnets on 5432, and
port 443 outside private address space for the webhook receivers. The VPC CNI
enforces NetworkPolicy itself; no separate policy engine runs.

**Edge.** A WAF web ACL on the ALB answers 429, in ledgerflow's error
format, to any source address above 1200 requests a minute, then applies
AWS's known-bad-inputs and common rule sets. It logs only what it blocks or
counts. See [the waf module](../terraform/modules/waf/README.md).

**Admission.** Kyverno checks every workload template before it is
admitted: no `:latest` or untagged images anywhere in the cluster, and in the
ledgerflow namespace probes, resource requests with a memory limit, a
non-root user, and images signed by this repository's build workflow with a
signed SBOM. Pods themselves are not checked, so scaling never waits on
Kyverno. See [policies/README.md](../policies/README.md).

**Secrets.** ESO renders the RDS-managed master secret into `DATABASE_URL` and
refreshes it every five minutes; Reloader restarts the Rollout when the Secret
changes. See [ADR 0003](adr/0003-secrets.md).

**Observability.** kube-prometheus-stack scrapes ledgerflow through a
ServiceMonitor. Multi-window burn-rate alerts on
`ledgerflow_http_request_duration_seconds` cover a 99.9% availability SLO
(5xx by the `code` label) and a "99% of requests under 250 ms" latency SLO.
Separate alerts watch money-moving operations that end in
`status="error"` (declines are business outcomes and do not count), webhook
delivery stopping or abandoning events, outbox lag, restarts and missing
metrics. Every alert links to a runbook in `observability/runbooks/`.

**Shutdown and startup.** On termination the pod sleeps 10 s in `preStop`
while the ALB deregisters it; ledgerflow then fails `/readyz`, keeps serving
for 5 s and drains in-flight requests for up to 20 s, inside the 40 s grace
period. On start, `ledgerflow serve` exits if the schema is behind the
binary, so a release whose migration did not run cannot serve.

**Database connections.** Each pod opens at most `pool_max_conns`
connections (10 in prod, set through `DATABASE_URL`). At the HPA maximum of 9
replicas that is 90, far below what db.m6g.large allows, which leaves room to
raise either number.

## Overload

Where excess load is turned away today, from the outside in:

1. **WAF**: one source address above 1200 requests a minute gets 429 with
   `Retry-After`. This stops one runaway client, not many clients together.
2. **HPA**: adds pods at 65% CPU of requests, within the nodes that exist;
   `business-critical` lets new pods displace tooling when nodes are full.
3. **ledgerflow**: with `config.rateLimit.rps` set, each API key has a token
   bucket and gets 429 with `Retry-After` beyond it, before touching the
   database. Buckets are per replica, so the real limit grows with the
   replica count; the setting is off until real per-client rates are known.
   Past that, every request has a 15 s deadline, statements 10 s and
   lock waits 5 s. A request that runs into any of them gets 503 with
   `Retry-After: 1`; nothing was committed, so retrying with the same
   `Idempotency-Key` is safe. Bodies over 64 KB get 413.
4. **Database**: each pod holds at most `pool_max_conns` connections;
   requests beyond that wait for one inside their deadline.

Two weak points, both in ledgerflow rather than here:

- **Nothing refuses work early in aggregate.** The per-key rate limit stops
  one client; there is no limit on requests in flight across all of them, so
  under overload requests queue for a pool connection until their 15 s
  deadline instead of being refused at once. Latency climbs all the way to
  the deadline before anything is shed. A bound on in-flight requests sized
  to the pool, answering 503 with `Retry-After` straight away, would shed
  earlier and more cheaply.
- **Readiness competes with requests for connections.** `/readyz` pings the
  database through the same pool with a 2 s timeout, and the probe (every
  5 s, 2 s timeout, two failures) takes a pod out after about 10 s. When the
  pool is saturated on every pod at once, every pod goes unready together,
  the ALB has no targets and answers 503 to everyone, load drops, pods come
  back, and the cycle can repeat. A readiness check that does not wait
  behind requests for a connection would keep a busy pod in service.

Clients retrying on `Retry-After: 1` all at once can sustain an overload;
they should add jitter.

## Failure modes

| Failure | What happens |
| --- | --- |
| One AZ lost | Nodes, NAT and pods in the other two keep serving; RDS fails over to the standby (prod); the ALB stops routing to the lost AZ |
| Bad release | Canary analysis aborts within one interval of a threshold being crossed; at most the current canary weight of traffic saw it |
| Failed migration | The sync fails at wave -1; the Rollout is untouched and the running version keeps serving. New pods of the new version could not start anyway: `serve` refuses a schema that is behind |
| Webhook receiver down | Transfers keep committing; events wait in the outbox and retry with backoff for 10 to 14 hours; `LedgerflowOutboxStalled` pages after 15 minutes without a delivery |
| Secrets Manager unreachable | ESO keeps the existing Kubernetes Secret; running and new pods are unaffected until a rotation |
| Argo CD down | Nothing in the cluster changes and workloads keep running; deployments wait |
| Prometheus down | Canary analysis gets no data and pauses; `LedgerflowMetricsAbsent` pages if any replica can still evaluate it |
| Database corrupted or deleted | Point-in-time restore into a new instance, then swap identifiers; see [the DR runbook](runbooks/disaster-recovery.md) |
| Region lost | With `dr_region` set (staging), restore from replicated backups in `eu-west-2` into a rebuilt environment; prod has no copy outside the region yet. See "Region" below |

## Region

`me-central-1` keeps ledger data in the Gulf, close to the customers the
service is built for, with three AZs for the zone spread and Multi-AZ RDS.
It is an opt-in region, so each account has to enable it before bootstrap.

`eu-west-2` is the documented alternative and the intended disaster-recovery
target. Nothing in this repository is region-specific beyond the values in
`terraform.tfvars`, the backend blocks and the per-environment chart values,
so a second region is a new environment directory plus a cluster entry in
`gitops/`.

Backups reach `eu-west-2` only where `dr_region` is set: RDS replicates its
automated backups there, and AWS Backup copies its daily and monthly
recovery points to a locked vault, both under keys created in that region.
Staging does this now. Prod does not: copying ledger data out of the Gulf
may conflict with residency rules that apply to it, and that has to be
confirmed first. A standby cluster is not built; the recovery environment
would be created from this repository at the time.
[ADR 0007](adr/0007-backups-and-dr.md) has the targets,
[the DR runbook](runbooks/disaster-recovery.md) the procedure.
