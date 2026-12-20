# 0003: Secrets from Secrets Manager through External Secrets and IRSA

- Status: accepted
- Date: 2026-12-20

## Context

ledgerflow takes `DATABASE_URL` and `WEBHOOK_SECRET` from its environment.
Neither value may appear in Git, in Terraform state or in CI logs, and the
database password should rotate without anyone handling it.

## Decision

- **AWS Secrets Manager is the source of truth.** Terraform creates the
  secret containers and their KMS key, never the values. An operator sets
  `ledgerflow/<env>/webhook` once with `aws secretsmanager put-secret-value`.
- **RDS manages the master password** (`manage_master_user_password`). RDS
  generates it, stores it in its own Secrets Manager secret under our KMS key,
  and rotates it every seven days.
- **External Secrets Operator** copies the values into a Kubernetes Secret.
  The `ExternalSecret` templates `DATABASE_URL` from the RDS secret's username
  and password plus the host, port and database name from chart values, and
  URL-encodes the password.
- **A namespaced `SecretStore`**, not a cluster-wide one. It authenticates
  with the `ledgerflow-secrets` service account, whose IRSA role can read only
  the two secrets above and decrypt only through Secrets Manager
  (`kms:ViaService`). The ESO controller itself holds no AWS permissions for
  application secrets, and the ledgerflow pods hold none at all.
- **Reloader** restarts the Rollout when the Secret's content changes, since
  environment variables are read once at process start.

## Consequences

- Rotation is hands-off but not invisible to new connections. RDS changes
  the password in place; until ESO's next refresh (five minutes) and the
  restart that follows, new connections with the old password fail. Existing
  pooled connections stay up. The refresh interval is set short for this
  reason, at a cost of about 9,000 `GetSecretValue` calls per secret per
  month, which is small.
- A restart triggered by Reloader is a normal rolling update: the Rollout
  restarts pods within the current revision, without a canary.
- The application connects as the RDS master user. That is convenient and
  wrong for least privilege; see the roadmap in the README.
- `sslmode=require` encrypts the connection but does not verify the server
  certificate. `verify-full` needs the RDS CA bundle in the image or mounted
  from a ConfigMap.

## Alternatives considered

- **Secrets Store CSI driver with the AWS provider.** Mounts secrets as files
  and can sync to a Kubernetes Secret, but runs a privileged DaemonSet on every
  node and needs a pod running before the Secret exists, which does not fit a
  migration Job that must run first.
- **SOPS or Sealed Secrets in Git.** Rotation becomes a commit, the
  decryption key is one more thing to protect and rotate, and RDS-managed
  rotation would be lost.
- **The application reads Secrets Manager directly.** Couples ledgerflow to
  AWS and breaks its environment-variable contract and the kind setup.
- **EKS Pod Identity instead of IRSA.** A reasonable choice that removes the
  OIDC provider. IRSA keeps each trust relationship in the role's own trust
  policy, visible in the same Terraform that grants its permissions.
