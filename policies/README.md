# policies

Kyverno admission policies, synced to both clusters by the `policies`
Application (wave -4, after Kyverno itself). They use the CEL-based
`policies.kyverno.io/v1` types; Kyverno 1.20 no longer enforces the older
`ClusterPolicy` kind.

| Policy | Scope | On failure to reach Kyverno |
| --- | --- | --- |
| `disallow-latest-tag` | every namespace except `kube-system` and `kyverno` | admit (fail open) |
| `require-probes` | policed namespaces; Deployments, StatefulSets, DaemonSets, Rollouts | reject |
| `require-resources` | policed namespaces; the above plus Jobs and CronJobs | reject |
| `require-run-as-non-root` | policed namespaces; same kinds | reject |
| `verify-image-signatures` | policed namespaces; images under `ghcr.io/chaudhryfarukh/` | reject |

A namespace is policed when it carries
`platform-gitops/workload-policies: enforced`. The ledgerflow Application sets
that label through `managedNamespaceMetadata`, next to the restricted Pod
Security Standard. Platform add-on namespaces are not policed: their charts
are pinned and rendered in CI, and some of their containers (cert-manager's
cainjector, hook Jobs) legitimately have no probes.

## Templates, not pods

Every policy matches controllers (Deployment, Rollout, Job and so on) and
checks their pod template; none matches Pods. A failing template is rejected
when Argo CD applies it, so the sync fails with Kyverno's message instead of a
ReplicaSet that cannot create pods. It also means pod creation never waits on
Kyverno: HPA scale-out, evictions and node rotation keep working while the
admission controller is down, even though four of the five policies fail
closed. What this gives up is coverage of bare Pods created by hand in a
policed namespace; the restricted Pod Security Standard still applies to
those.

## Signatures

`verify-image-signatures` trusts one keyless identity: this repository's
`build-sign-image.yml`, run from `main` or a release tag, as issued by GitHub
Actions' OIDC provider. Application repositories call that workflow, so a new
service needs no policy change. The image must be referenced by digest (the
promotion flow already guarantees that) and carry an SPDX SBOM attestation
signed in the same run. Kyverno fetches signatures from GHCR and checks them
against the public Sigstore instance, so the admission controller needs
egress to `ghcr.io` and Sigstore's endpoints; results are cached per digest.
Digests are not mutated into the spec (`mutateDigest: false`): Argo CD would
see every workload as drifted.

## Tests

```sh
make policies-test    # kyverno test: fixtures in tests/ that each break one rule
make policies-check   # kyverno apply: every rendered ledgerflow manifest passes
```

`scripts/render-addons.sh` also runs `disallow-latest-tag` over every rendered
upstream add-on, since that policy applies to them. The signature policy is
only unit-tested on its offline paths (other registries pass, our registry by
tag fails); verifying a real signature needs GHCR and Rekor and is exercised
in the cluster.

## Exceptions

`PolicyException` support is off (the chart default). If one is ever needed,
turn it on restricted to the `kyverno` namespace
(`features.policyExceptions.namespace`), which only the platform AppProject
can write to. The ledgerflow AppProject cannot create any `policies.kyverno.io`
object.
