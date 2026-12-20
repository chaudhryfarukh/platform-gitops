# 0002: Deliver with Argo CD, one instance per cluster

- Status: accepted
- Date: 2026-12-20

## Context

Something has to apply manifests to the clusters. The options are a push
from CI (`helm upgrade` in a workflow) or a pull-based reconciler inside the
cluster. A push needs cluster-admin credentials in CI and notices drift only
when the next deployment happens to overwrite it.

## Decision

- Argo CD, pull-based, with automated sync, pruning and self-heal.
- One Argo CD per cluster. Staging's Argo CD can reach nothing in prod and
  the reverse.
- App of apps: a small Helm chart (`gitops/root`) renders one Application per
  add-on plus `observability` and `ledgerflow`, ordered by sync waves.
- Argo Rollouts for canaries, since it is from the same project and Argo CD
  understands Rollout health natively.

## Consequences

- CI never holds Kubernetes credentials. A release is a merged PR that
  changes `gitops/envs/<env>/ledgerflow.yaml`; the Git history is the
  deployment log.
- Manual `kubectl` changes are reverted by self-heal. In an incident, turn
  off auto-sync on `root` and then on the affected Application (`argocd app
  set <app> --sync-policy none`); otherwise `root` restores the child's sync
  policy within one reconcile. Turn both back on once the fix is in Git.
- Sync waves between child Applications only wait if Argo CD assesses
  Application health, which it stopped doing by default in 1.8. The argo-cd
  values restore it with a health check for `argoproj.io/Application`.
- Argo CD manages itself after the first `helm install`. An Argo CD upgrade
  is a chart version bump in `gitops/root/values.yaml` like any other add-on.
- Two Argo CD instances mean two UIs and two sets of SSO configuration.

## Alternatives considered

- **Flux.** Equally capable as a reconciler. Argo CD was chosen for sync
  hooks and waves (used by the migration Job), the UI for people who do not
  live in `kubectl`, and AppProjects for scoping what each Application may
  create.
- **A hub Argo CD managing both clusters.** One UI, but staging's control
  plane would hold prod credentials and an outage of the hub would stop
  deployments everywhere.
- **ApplicationSet with a cluster generator.** Worth it with many clusters.
  With two clusters whose values differ in more than a name, a Helm chart
  with `values-<env>.yaml` is easier to read and review.
- **Push from CI.** Rejected for the credentials and drift reasons above.
