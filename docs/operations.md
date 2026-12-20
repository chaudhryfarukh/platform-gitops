# Day-2 operations

Routine work on a running environment that is not a ledgerflow release:
Kubernetes upgrades, node rotation and secret rotation. Releases are in
[gitops/README.md](../gitops/README.md#releasing-and-promoting-ledgerflow),
restores in [runbooks/disaster-recovery.md](runbooks/disaster-recovery.md),
API keys in [runbooks/api-keys.md](runbooks/api-keys.md).

Everything below goes through a pull request and staging first. Terraform
changes are applied by `.github/workflows/terraform.yml` after the merge,
staging then prod, each behind its GitHub environment's reviewers. Each
environment has its own `terraform.tfvars`, so "staging first" means two pull
requests: staging, then prod once staging has run on the change for a while.

Commands use prod names; replace `prod` with `staging` where it applies.

## Kubernetes upgrades

EKS upgrades one minor at a time and cannot go back. The clusters use
standard support only (`upgrade_policy`), so when a minor's standard support
ends AWS upgrades the control plane itself. Upgrade before that, on our
schedule:

```sh
aws eks describe-cluster-versions --cluster-versions 1.35 \
  --query 'clusterVersions[0].endOfStandardSupportDate'
```

If AWS did upgrade a cluster first, set `kubernetes_version` to the version it
now runs before anything else: the plan would otherwise try to downgrade it,
which EKS refuses.

### Before

1. Read the Kubernetes and EKS release notes for the target minor, for
   removed APIs and changed defaults.
2. Ask EKS what it found on the cluster:
   ```sh
   aws eks list-insights --cluster-name ledgerflow-prod --filter categories=UPGRADE_READINESS
   aws eks describe-insight --cluster-name ledgerflow-prod --id <insight id>
   ```
   Deprecated API calls show up here with the client that made them.
3. Render this repository's manifests against the target version.
   kubeconform validates them with that version's schemas, so an API it
   removed fails here:
   ```sh
   make chart K8S_VERSION=1.36.0
   ```
   `make addons K8S_VERSION=1.36.0` renders the add-ons the same way but
   skips objects it has no schema for, so it cannot prove them clean; steps
   2 and 4 cover the add-ons.
4. Check that every add-on in `gitops/root/values.yaml` supports the target
   minor, and upgrade the ones that do not in a pull request of their own
   first. Kyverno matters most: its policies for ledgerflow's namespace fail
   closed, so a broken admission controller stops every ledgerflow deploy.
   Pods are not checked, so running workloads keep scheduling either way.
5. Move CI to the target minor in the same pull request as the upgrade:
   `K8S_VERSION` in the `Makefile` and `scripts/render-addons.sh`, and
   `KIND_NODE_IMAGE` in `.github/workflows/chart.yml` (an image built for
   the pinned kind release).

### Upgrade

Set `kubernetes_version` in `terraform/environments/staging/terraform.tfvars`
to the next minor. If `node_release_version` is set there, set it to a
release of the new minor in the same change (see below), or remove it to
take the newest. The plan comment on the pull request should show, all as
in-place updates:

- `module.eks.aws_eks_cluster.this`: `version`
- `module.eks.aws_eks_addon.*`: `addon_version`, to the EKS default for the
  new minor
- `module.eks.aws_eks_node_group.this["general"]`: `version`

Terraform applies them in that order: control plane, then the CNI and
kube-proxy, then the node groups (a rolling replacement, as in node rotation
below), then CoreDNS and the EBS CSI driver.

The apply job's AWS session lasts at most an hour (`max_session_duration`
on the apply role). If it runs out while nodes are still being replaced, AWS
carries on. Wait for the update to finish, then re-run the job; the new plan
reads the cluster as it is and applies what is left:

```sh
aws eks list-updates --name ledgerflow-prod --nodegroup-name general
aws eks describe-update --name ledgerflow-prod --nodegroup-name general --update-id <id>
```

### After

- `kubectl get nodes` shows the new version on every node.
- Argo CD: every Application `Synced` and `Healthy`.
- `kubectl get policyreports -A` shows no new failures.
- The ledgerflow dashboard shows no change in errors or latency.

Leave staging on the new minor for at least a week of normal use, then make
the same change for prod.

## Node rotation

Nodes run the EKS-optimized Amazon Linux 2023 AMI. AWS publishes new
releases for kernel and package fixes; the node groups move to one when
`node_release_version` changes. Find the newest release for the cluster's
minor:

```sh
aws ssm get-parameter --query Parameter.Value --output text \
  --name /aws/service/eks/optimized-ami/1.35/amazon-linux-2023/x86_64/standard/recommended/release_version
aws eks describe-nodegroup --cluster-name ledgerflow-prod --nodegroup-name general \
  --query nodegroup.releaseVersion
```

Set it in the environment's `terraform.tfvars`:

```hcl
node_release_version = "1.35.2-20261210"
```

On apply, EKS adds new nodes in every Availability Zone, then cordons and
drains the old ones, up to a third of each group at a time. Drains respect
PodDisruptionBudgets:

- ledgerflow allows one pod down at a time, so prod keeps at least two of
  its three minimum replicas serving. Its zone spread is `DoNotSchedule`:
  an evicted pod waits for room in the AZ it has to go to rather than
  doubling up in another, and the new node there is where it lands.
- Kyverno runs three admission replicas with a budget, so Argo CD syncs
  keep being admitted while nodes change.
- Prometheus and Alertmanager keep their data on EBS volumes, which live in
  one AZ. They restart on a new node in the same AZ; if one stays `Pending`,
  check that its AZ has a node with room.

If a pod cannot be evicted within 15 minutes, usually a budget that allows
no disruption, EKS stops the update and the apply fails. Fix the budget or
the replica count and re-run the job. The module does not set
`force_update_version`, on purpose: forcing would evict the pods regardless.

Watch it with:

```sh
kubectl get nodes -L node-group,topology.kubernetes.io/zone -o wide -w
kubectl get pods -A --field-selector=status.phase=Pending
```

### One bad node

Nodes that report unhealthy are replaced by EKS node auto repair
(`node_repair_config`). For a node that is healthy by that measure but
misbehaving, drain it and terminate the instance; the node group's Auto
Scaling group replaces it:

```sh
kubectl drain <node> --ignore-daemonsets --delete-emptydir-data --timeout=15m
aws ec2 terminate-instances --instance-ids <instance id>
```

Staging runs Spot nodes. EKS drains a Spot node when AWS sends a rebalance
recommendation, so the same budgets apply to interruptions there.

## Secret rotation

| Secret | Kept in | Rotated |
| --- | --- | --- |
| Database master password | RDS-managed secret | by RDS every seven days |
| Webhook signing key | Secrets Manager `ledgerflow/<env>/webhook`, key `secret` | by hand, in order (below) |
| API keys | ledgerflow's database | by hand, [runbooks/api-keys.md](runbooks/api-keys.md) |
| Grafana admin login | Secrets Manager `platform/<env>/grafana-admin` | by hand |
| Slack webhook URL, PagerDuty routing key | Secrets Manager `platform/<env>/alertmanager` | when Slack or PagerDuty issue new ones |
| KMS keys | every module | by AWS every year (`enable_key_rotation`) |
| ALB certificate | ACM | by ACM, while the DNS validation record exists |

There are no long-lived AWS keys to rotate: CI uses GitHub OIDC, pods use
IRSA, and images are signed keyless.

Secrets Manager values reach the cluster through External Secrets: every
five minutes for ledgerflow, every hour for the monitoring secrets. To pick
up a change straight away:

```sh
kubectl -n monitoring annotate externalsecret <name> force-sync=$(date +%s) --overwrite
```

### Database master password

Nothing to do. To rotate now, for example after someone saw the value:

```sh
aws secretsmanager rotate-secret \
  --secret-id "$(terraform -chdir=terraform/environments/prod output -raw database_master_secret_arn)"
```

New database connections fail from the rotation until External Secrets has
the new value and Reloader has restarted the pods, up to five minutes plus
the restart ([ADR 0003](adr/0003-secrets.md)). Existing pooled connections
keep working. Rotate in a quiet hour.

### Webhook signing key

ledgerflow signs each delivery with one key, so the receiver has to accept
the old and the new key while the change rolls out.

1. Generate the new key and give it to the receiver's owner through their
   secret store:
   ```sh
   key=$(openssl rand -hex 32)
   ```
2. The receiver deploys with both keys accepted (with ledgerflow's
   `outbox.Verify`, one call per key).
3. Store it for ledgerflow:
   ```sh
   aws secretsmanager put-secret-value --secret-id ledgerflow/prod/webhook \
     --secret-string "$(jq -cn --arg s "$key" '{secret: $s}')"
   unset key
   ```
   Within five minutes External Secrets updates the Secret and Reloader
   restarts the pods. Every attempt is signed when it is sent, so retries of
   older events carry the new signature too.
4. Dashboard "Outbox deliveries per second by result": `delivered` steady,
   no rise in `retry`.
5. The receiver drops the old key.

### Grafana admin login

```sh
aws secretsmanager put-secret-value --secret-id platform/prod/grafana-admin \
  --secret-string "$(jq -cn --arg p "$(openssl rand -base64 24)" '{user: "admin", password: $p}')"
kubectl -n monitoring annotate externalsecret grafana-admin force-sync=$(date +%s) --overwrite
kubectl -n monitoring rollout restart deployment kube-prometheus-stack-grafana
```

Grafana runs without persistence and creates the admin user from the Secret
at startup, so the restart is what applies the new password.

### Alertmanager receivers

Put the new Slack webhook URL or PagerDuty routing key into
`platform/<env>/alertmanager` with `put-secret-value`, keeping the other
key as it is, and force a sync of `alertmanager-receivers`. Alertmanager
reads both from files when it sends, and the kubelet updates the mounted
Secret within a minute or two, so no restart is needed. Revoke the old
webhook or key in Slack or PagerDuty only after a test notification has
arrived through the new one.
