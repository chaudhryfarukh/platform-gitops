# LedgerflowOutboxEventsAbandoned

**Severity:** ticket.

## Meaning

At least one outbox event used up its 20 delivery attempts (10 to 14 hours of
retries with backoff) in the last 15 minutes. ledgerflow set `failed_at` on it
and will never send it again. The transfer it describes is recorded; the
receiver was not told.

## What to look at

1. Which events, and why:
   ```sh
   kubectl -n ledgerflow logs -l app.kubernetes.io/component=server --since=30m \
     | grep '"msg":"outbox event abandoned"'
   ```
   Each line has `event_id`, `type`, `attempts` and the last error.
2. One event or many? Dashboard "Outbox deliveries per second by result",
   series `failed`. Many at once usually means a receiver outage that outlasted
   the retry window; one usually means a payload the receiver rejects.

## Resolution

Fix the receiver side first, then requeue the events. Receivers deduplicate on
`Ledgerflow-Event-Id`, so sending an event again is safe. Through the team's
database access procedure, for the affected IDs only:

```sql
-- What was abandoned, and the receiver's last answer.
SELECT event_id, type, attempts, failed_at, last_error
FROM outbox_events
WHERE failed_at > now() - interval '1 day'
ORDER BY failed_at;

-- Requeue the events the receiver can now accept.
UPDATE outbox_events
SET failed_at = NULL, attempts = 0, next_attempt_at = now()
WHERE event_id IN ('7c9e6679-7425-40de-944b-e07fc1f90ae7')
  AND failed_at IS NOT NULL AND delivered_at IS NULL;
```

The dispatchers pick them up within a second. Never delete outbox rows.
