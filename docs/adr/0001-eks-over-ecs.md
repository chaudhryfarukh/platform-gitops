# 0001: Run ledgerflow on EKS rather than ECS

- Status: accepted
- Date: 2026-12-20

## Context

ledgerflow is one stateless Go service with a PostgreSQL database and an
outbox worker in the same process. On its own it would run on ECS with
Fargate, with less to operate: no control plane version to upgrade, no
cluster add-ons, no node groups.

The platform is not only for ledgerflow. It is meant to host the next few
services with the same delivery and operations model, and the requirements
we care about are:

- deployments declared in Git and reconciled, with drift corrected;
- canary releases gated on the service's own metrics (error ratio and p95
  from Prometheus), not only on load balancer health checks;
- per-service network isolation;
- one local environment (kind) that runs the same chart as staging and prod.

## Decision

Use EKS with managed node groups, Argo CD for delivery, Argo Rollouts for
canaries and kube-prometheus-stack for metrics.

## Consequences

- The control plane costs a fixed fee per cluster per month, and the add-ons
  (Argo CD, Prometheus, ESO, the load balancer controller) take roughly a
  node's worth of capacity before any application runs.
- EKS minor versions leave standard support about 14 months after release.
  Falling behind moves the cluster onto extended support at six times the
  control plane fee, so upgrades are a recurring, scheduled task (roughly
  three a year), not an occasional one.
- Everything in `charts/` and `gitops/` is plain Kubernetes and runs on kind,
  which is how the chart is exercised locally.
- The team has to know Kubernetes. For a single service owned by a team
  without that knowledge, this would be the wrong trade.

## Alternatives considered

- **ECS on Fargate with CodeDeploy blue/green.** Simpler and cheaper for one
  service. Canary traffic shifting exists, but rollback is driven by
  CloudWatch alarms rather than queries against the service's own histograms,
  there is no GitOps reconciler, and there is no local equivalent. If the
  platform stays at one service, this is the cheaper choice and worth
  revisiting.
- **App Runner.** No private networking control fine enough for the database
  subnets and egress rules we want, and no canary support.
- **Self-managed Kubernetes on EC2.** All of the operational cost of EKS plus
  running etcd and the control plane ourselves, for no benefit at this size.
