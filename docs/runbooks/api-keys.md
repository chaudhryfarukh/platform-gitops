# API keys

From 0.2.0, ledgerflow answers 401 on `/v1` unless the request carries
`Authorization: Bearer <key>` (`config.authMode: apikey`, the chart's
default). Keys live in ledgerflow's own database as SHA-256 hashes and are
managed with the `ledgerflow apikey` subcommand, never over HTTP: whoever
can mint a key can write as any actor. Probes, `/metrics` and
`/openapi.yaml` need no key.

The commands below run the CLI inside a running ledgerflow pod, which already
has `DATABASE_URL`. Use `kubectl exec`, not a Job: a Job's output ends up in
pod logs and wherever logs are shipped, and `create` prints the token.

```sh
pod=$(kubectl -n ledgerflow get pod -l app.kubernetes.io/component=server \
  --field-selector=status.phase=Running -o name | head -1)
lf() { kubectl -n ledgerflow exec "$pod" -c ledgerflow -- /usr/local/bin/ledgerflow "$@"; }
```

Only cluster admins can exec into the namespace; that is the access that
mints keys.

## Issue a key

One actor per client service (`svc:<name>`), one key per deployment of that
client:

```sh
token=$(lf apikey create -actor svc:checkout -name "checkout prod")
```

`create` prints only the token (`lfk_<id>_<secret>`) on stdout and the key
id on stderr. Hand the token over through the client's own secret store,
for example straight into its Secrets Manager secret:

```sh
aws secretsmanager put-secret-value --secret-id <client secret> --secret-string "$token"
unset token
```

Not through chat, tickets or email. The secret cannot be shown again; a lost
token means a new key.

## Rotate a client's key

Several keys can share an actor, and the actor scopes idempotency keys, so a
retry that straddles the switch is still answered from the store.

1. Issue a second key for the same actor.
2. The client deploys with the new key.
3. `lf apikey list` shows `last used` for both. Once the old key has not been
   used for a day, revoke it: `lf apikey revoke <old id>`.

Each replica caches a verified key for 30 seconds, so a revoked key keeps
working for up to that long.

## Revoke a leaked key

`lf apikey revoke <id>` straight away, then issue a replacement. The id is
the part of the token between `lfk_` and the second underscore, and appears
in request logs as `key_id`, which shows what the key was used for.

## Moving an environment from 0.1 to API keys

0.1 had no authentication, and switching 0.2 straight to `apikey` would turn
every existing caller away. The staging and prod values therefore start in
`gateway` mode, which behaves like 0.1. Keys can only be minted once 0.2 and
its migrations are running.

1. Promote 0.2.0 as usual. It runs migrations 0005 to 0007 and keeps
   accepting callers as before.
2. Issue a key per client as above and have each client send it. In gateway
   mode the header is ignored, so this changes nothing yet.
3. Set `config.authMode: apikey` in `charts/ledgerflow/values-staging.yaml`.
   The change rolls out as a canary, and the analysis aborts it when more
   than `rollout.analysis.maxUnauthorizedRate` (5%) of the canary's requests
   get 401, which is what clients without a working key look like. Rejected
   requests are logged with actor `anonymous`, so find the clients from the
   other side: after the attempt, `lf apikey list` shows keys with no
   `last used`, whose clients did not send them. Fix those and retry.
4. Once staging has run on keys for a few days, do the same for prod.

Remove the gateway setting rather than leaving it as an option: in gateway
mode anyone who can reach the ALB can write under any name in `X-Actor`.
