# LedgerflowClientsUnauthorized

**Severity:** ticket.

## Meaning

For 15 minutes, more than 5% of `/v1` requests (and at least 50 of them)
have been answered 401 `unauthorized`: no `Authorization: Bearer` header, or
a key ledgerflow does not accept (mistyped, revoked, or from another
environment). ledgerflow itself is fine, and these 401s do not count against
the availability SLO, but the caller's requests, payments included, are not
being processed.

This only happens with `config.authMode: apikey`. In `gateway` mode
ledgerflow never answers 401.

## What to look at

The helper `lf` used below is defined in
[docs/runbooks/api-keys.md](../../docs/runbooks/api-keys.md).

1. When it started. Dashboard **ledgerflow**, "Requests per second by status
   code". Line the start up with:
   - a ledgerflow sync in Argo CD that switched `config.authMode` to
     `apikey` (a canary with too many 401s aborts on its own; one under 5%
     gets through and ends up here);
   - a key revocation (`lf apikey list -all` includes revoked keys and when
     they were revoked);
   - a deploy of one of the calling services.
2. Which routes. The 401s are logged with actor `anonymous` and no `key_id`,
   because ledgerflow could not tell who called; the route narrows it down:
   ```sh
   kubectl -n ledgerflow logs -l app.kubernetes.io/component=server --since=15m \
     | grep '"status":401' | grep -o '"route":"[^"]*"' | sort | uniq -c | sort -rn
   ```
3. Which key stopped being used. `lf apikey list -all` shows `LAST USED` per
   key, accurate to about 30 seconds. A key that was in use until the 401s
   started and is idle since belongs to the caller that lost it.

## Resolution

Tell the caller's owner which key they should be sending. If their key was
revoked by mistake, revocation cannot be undone: issue a new key for the same
actor (idempotency keys are scoped by actor, so their retries still work) and
hand it over as described in the API keys runbook. Do not switch the
environment back to `gateway` to stop the alert; that lets anyone who reaches
the ALB write under any name.
