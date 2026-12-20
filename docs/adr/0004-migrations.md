# 0004: Database migrations as a single Job per release

- Status: accepted
- Date: 2026-12-20

## Context

`ledgerflow migrate` applies pending schema migrations and exits. It has to
run before a new version serves traffic. The usual places to run it are an
initContainer in every pod, a Job tied to the release, or the application
migrating at startup.

## Decision

Run migrations as one Kubernetes Job per release:

- under Argo CD, a `Sync` hook in wave -1: after the `ExternalSecret` (wave -2)
  has produced `DATABASE_URL`, before the Rollout and Services (wave 0)
  change;
- under plain Helm (the kind cluster), a `pre-install,pre-upgrade` hook. Argo
  CD ignores the Helm hook annotations when its own are present, so one
  manifest serves both;
- `backoffLimit: 0` and `activeDeadlineSeconds: 600`: a migration that fails
  is not retried blindly and one that hangs on a lock does not block the
  release forever;
- the previous run's Job is deleted only when the next one is created, so its
  logs stay available until then.

## Consequences

- A failed migration fails the sync. The Rollout is never updated, and the
  running version keeps serving against the unchanged schema.
- ledgerflow backs this up from its side: `serve` refuses to start while any
  migration is pending, so a release that skipped the Job fails visibly at
  start instead of serving against the wrong schema. `migrate` holds a
  Postgres advisory lock, so a Job retried by hand or a second run alongside
  it waits rather than conflicts.
- The old version keeps serving during the whole canary, and a rollback is
  an image revert with no schema change. So every migration has to work with
  both the previous and the new release: expand (add nullable columns, new
  tables, backfill), release, then contract in a later release once nothing
  reads the old shape.
- Migrations are forward-only. Undoing one is a new migration.
- Long-running data migrations do not belong in this Job; they belong in the
  application as a background task that can be resumed.

## Alternatives considered

- **initContainer.** Runs in every pod, on every reschedule and every HPA
  scale-out. The advisory lock makes that safe but serial: pods queue behind
  each other at start. A broken migration shows up as CrashLoopBackOff across
  pods instead of one failed sync, and every scale-out waits for a schema
  check.
- **Migrate at application startup.** The same problems as the
  initContainer, plus the serving process needs DDL privileges.
- **A separate pipeline step in CI.** CI would need network access to the
  database and credentials for it, which the GitOps model avoids.
