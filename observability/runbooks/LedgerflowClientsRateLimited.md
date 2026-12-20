# LedgerflowClientsRateLimited

**Severity:** ticket.

## Meaning

For half an hour, more than 5% of `/v1` requests (and at least 100 every 15
minutes) have been answered 429 `rate_limited`. Some caller keeps exceeding
its per-key token bucket (`config.rateLimit` in the chart values). Those
requests never reached the database, and the 429s do not count against the
availability SLO.

This needs `config.rateLimit.rps` set; it is 0 (off) by default.

Either the caller sends more than it should (a retry loop that ignores
`Retry-After`, a batch job without pacing), or the limit is below what real
traffic needs.

## What to look at

1. Which key. Rate-limited requests are logged with the caller's `actor` and
   `key_id`:
   ```sh
   kubectl -n ledgerflow logs -l app.kubernetes.io/component=server --since=15m \
     | grep '"status":429' | grep -o '"key_id":"[^"]*"' | sort | uniq -c | sort -rn
   ```
   The same key's successful requests, with `"status":2` instead of 429, show
   how much it gets through.
2. The limit actually in force. Buckets are per replica, so a key can get up
   to `rps` times the number of running pods. During a scale-in the
   effective limit drops with the pod count, which can start this alert
   without the caller changing anything.
3. Whether the caller backs off. Hundreds of 429s per second from one key
   while its successful rate stays at the limit means it retries without
   waiting for `Retry-After`.

## Resolution

A caller that retries too hard: tell its owner, with the `key_id` and the
log lines. Nothing to change here.

A limit that is too low for legitimate traffic: raise `config.rateLimit.rps`
(and `burst`) in `charts/ledgerflow/values-<env>.yaml`. The limit applies to
every key alike and is what stops one caller from holding every database
connection, so raise it in steps and watch "p95 latency by route" after each.
