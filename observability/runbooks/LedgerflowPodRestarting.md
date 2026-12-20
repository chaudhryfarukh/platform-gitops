# LedgerflowPodRestarting

**Severity:** ticket.

## Meaning

A ledgerflow container restarted more than three times in 30 minutes. The
other replicas are usually absorbing the traffic, but capacity is reduced and
a crash loop often precedes an outage.

## What to look at

```sh
kubectl -n ledgerflow describe pod <pod>          # Last State: reason and exit code
kubectl -n ledgerflow logs <pod> --previous       # output of the crashed container
```

- **OOMKilled**: memory limit (512Mi in prod) too low for the current load,
  or a leak. The "Memory working set by pod" panel shows which.
- **Liveness probe failures**: the process is alive but `/healthz` is not
  answering within 2 seconds, typically a blocked event loop or GC pressure.
  Do not raise the timeout before understanding why.
- **Exit code 1 at start**: configuration. A missing `DATABASE_URL` or
  `WEBHOOK_SECRET` key shows up as `CreateContainerConfigError` instead; check
  the ExternalSecret status.
- **Only on one node**: drain the node and let EKS node auto-repair replace it.

## Resolution

Fix the cause; restarting the Rollout without one just resets the counter.
