# ADR-0008: Use a Transactional SQL Outbox for Notification Events

- **Status:** Documented prototype choice
- **Recorded:** 2026-12-13
- **Relevant areas:** Application and messaging engineering

## Context

Mortgage submission must remain durable and attributable even when downstream
notification delivery is unavailable. Publishing a Service Bus message outside
the SQL transaction can result in lost notification events. Publishing inside
the transaction is not supported as an atomic operation with Azure SQL and
Service Bus.

## Decision

For SQL-backed submissions:

1. The `MortgageApplication` aggregate raises an `ApplicationSubmitted` domain
   event when `Submit()` succeeds and buffers audit entries it records. The SQL
   repository saves the aggregate snapshot, its pending audit entries and one
   `dbo.MortgageOutbox` row per pending event (event type plus the serialised
   integration message) in the same EF Core SQL transaction, then marks the
   aggregate persisted.
2. After commit, send a best-effort Service Bus wake-up message.
3. Run the Outbox Publisher to read, lease and publish pending outbox rows.
4. Publish notification messages to the notifications queue. An independent
   hourly job uses the same publisher to retry eligible pending rows.

The wake-up is an optimization and scale-from-zero signal, not the source of
truth. Locally, the publisher polls every 30 seconds and can also discover
older pending events.

## Rationale

The SQL transaction ensures the domain change and pending event commit together.
Raising the event in the domain, rather than inferring it in the repository
from a status diff, means new integration events need no persistence changes:
the outbox is keyed by event type and already stores the message payload, so
the publisher is event-agnostic.
The outbox avoids an event disappearing merely because Service Bus is unavailable
at the time of submission.

Separate wake-up and queue messages allow Azure Container Apps to scale the
publisher from zero while preserving durable SQL state. The scheduled job
provides a separate recovery trigger for lost wake-ups and expired leases.
Its Azure execution still needs live validation.

## Consequences

### Positive

- Submission, audit history and pending event are consistent in SQL.
- The notification queue is not a single point of truth.
- The publisher can retry independently of the Mortgage API.
- Lost wake-up messages do not immediately lose the notification event.

### Negative

- The SQL transaction and Service Bus send are not atomic.
- A crash after publishing but before marking SQL published can create duplicates.
- A failed schedule, outage or unexpired lease can delay recovery beyond an hour.
- Azure scale-from-zero behavior remains dependent on live validation.

## Alternatives considered

### Publish directly from the Mortgage API

Rejected because an unavailable queue or process crash could lose the event
despite a committed application change.

### Distributed transaction across SQL and Service Bus

Rejected because it would couple availability and would add distributed
transaction complexity without an operational benefit for this prototype.

### Change data capture or database polling only

More suitable for some production designs, but not required by the current
prototype. Production must assess whether the hourly scheduled reconciliation
meets its delivery objectives.

## Change history

- **2026-12-20:** Replaced the submission-only `dbo.SubmissionOutbox` table
  (one row per application) with the generic `dbo.MortgageOutbox` table.
  Migration `20261220213527_GenericMortgageOutbox` renames the table, relaxes
  the unique application index and backfills `EventType` and `Payload` for
  existing rows so previously pending events still publish unchanged. The
  outbox publisher identity grant moved to the new table name.

## Delivery expectations

The publisher can retry and produce duplicates, so consumers must deduplicate.
Delivery is not guaranteed within a bounded time: a failed recovery job or
prolonged outage can leave a row pending until an operator intervenes. Production
requires monitored reconciliation and tested recovery.
Exactly-once notification delivery is not claimed.

