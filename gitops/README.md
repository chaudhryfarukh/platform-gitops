# gitops

Everything Argo CD runs, for both clusters. Each cluster runs its own Argo
CD: prod never holds credentials for staging and the reverse, and a broken
staging control plane cannot touch prod.

```
gitops/
  bootstrap/root-<env>.yaml   the one manifest applied by hand
  root/                       app of apps (a small Helm chart)
    values.yaml               add-ons, pinned chart versions, sync waves
    values-<env>.yaml         per-cluster IDs from `terraform output`
  platform/<add-on>/          Helm values per add-on, plus values-<env>.yaml overrides
  platform/platform-config/   our own bits: gp3 StorageClass, platform secrets
  envs/<env>/ledgerflow.yaml  image tag and digest per environment
```

The root Application renders `gitops/root` with `values-<env>.yaml`, which
produces two AppProjects and one Application per add-on, plus
`observability` (rules and dashboards from `/observability`) and `ledgerflow`
(the chart from `/charts/ledgerflow`).

## Order of operations

Sync waves on the child Applications, enforced through a custom health check
for `argoproj.io/Application` (Argo CD stopped assessing child app health in
1.8; without it waves do not wait for anything):

| Wave | Applications | Why here |
| ---: | --- | --- |
| -6 | prometheus-operator-crds | every later chart can ship a ServiceMonitor |
| -5 | argo-cd, cert-manager, metrics-server, kyverno | webhook certs, HPA metrics, admission policies before any workload |
| -4 | external-secrets, aws-load-balancer-controller, argo-rollouts, reloader, vertical-pod-autoscaler | need cert-manager; VPA CRDs before ledgerflow's VPA object |
| -3 | platform-config | needs ESO CRDs; creates the Grafana and Alertmanager secrets and the PriorityClasses |
| -2 | kube-prometheus-stack | needs gp3 and those secrets |
| -1 | observability, opencost | need PrometheusRule CRDs, Grafana's sidecar and Prometheus itself |
|  0 | ledgerflow | needs all of the above |

Inside the ledgerflow Application the chart orders itself: service accounts
(wave -3), `SecretStore` and `ExternalSecret` (-2), the migration Job as a
Sync hook (-1), then the Rollout, Services and Ingress (0).

## Bootstrapping a cluster

```sh
aws eks update-kubeconfig --name ledgerflow-staging --region me-central-1
helm repo add argo https://argoproj.github.io/argo-helm
helm install argo-cd argo/argo-cd -n argocd --create-namespace \
  --version 10.20.12 -f gitops/platform/argo-cd/values.yaml
kubectl apply -f gitops/bootstrap/root-staging.yaml
```

From then on Argo CD manages itself through the `argo-cd` Application, with
the same values file the bootstrap used. The repository is assumed public; for
a private one add a repository Secret (GitHub App credentials) before applying
the root app.

## Releasing and promoting ledgerflow

The image tag lives in exactly one small file per environment,
`envs/<env>/ledgerflow.yaml`. Nothing else about a release changes, so a
promotion diff is two lines and easy to review.

1. **Build.** A tag push in the ledgerflow repo calls this repo's reusable
   workflow (`.github/workflows/build-sign-image.yml`): multi-arch build,
   push to GHCR, SBOM from syft attached as an attestation, keyless cosign
   signature. It outputs the digest.
2. **Staging.** The ledgerflow workflow then opens a PR here that sets `tag`
   and `digest` in `envs/staging/ledgerflow.yaml`. Merging it is the deploy:
   Argo CD syncs, the migration hook runs, and the Rollout starts a canary in
   staging (25% for 2 minutes, then 50%), with background analysis on error
   rate, the share of 401s and p95 latency. A failed analysis aborts and traffic returns to the
   stable ReplicaSet.
3. **Promote.** Once staging has run the release, the **Promote** workflow
   (`.github/workflows/promote.yml`, or `make promote` locally) copies the
   tag and digest from staging into `envs/prod/ledgerflow.yaml` and opens a PR.
   It refuses to promote an image without a digest, so prod always runs
   exactly the bytes staging ran. The PR needs a review from CODEOWNERS.
4. **Prod.** Merge, Argo CD syncs, the canary starts at 5% for 5 minutes,
   then 20% and 50% for 10 minutes each, with stricter thresholds (0.5% errors,
   250 ms p95). With no canary traffic the analysis is inconclusive and the
   rollout pauses rather than promoting blind.

Rolling back is the same path in reverse: revert the promotion PR. During a
canary, `kubectl argo rollouts abort ledgerflow -n ledgerflow` shifts traffic
back immediately; the revert then stops Argo CD from retrying.

Database migrations run before the canary starts and the old version keeps
serving during it, so every migration has to be backward compatible with the
previous release (expand, deploy, contract). See
`docs/adr/0004-migrations.md`.
