# ADR-0009: Use Retryable Notification Processing

- **Status:** Documented prototype choice
- **Recorded:** 2026-12-13
- **Relevant areas:** Notification and operational engineering

## Context

Service Bus, the outbox publisher and the notification worker may crash or
timeout independently. Duplicate queue messages are possible, especially after
an ambiguous publish or receive outcome. Email providers can also accept a
request and still expose uncertain delivery.

## Decision

Implement retryable notification processing that tolerates duplicate messages:

- the worker uses the event identifier as a deduplication key;
- it records one notification row per event in the notification database;
- provider mode records separate attempt state, payload fingerprints and
  provider idempotency keys;
- explicit delivery failure and invalid messages are dead-lettered;
- duplicates are considered successful or ignored rather than creating another
  business notification;
- the outbox event is marked published only after publisher send succeeds.

By default the local and Azure worker records simulated notifications and does
not send email. Optional Resend mode sends only to an operator-controlled demo
inbox.

## Rationale

Retry and deduplication make processing more resilient to crashes and
uncertainty, at the cost of occasionally observing duplicates. They do not
guarantee delivery: a lost wake-up may leave an outbox event pending until
another trigger or manual recovery. Idempotent worker behavior is simpler
than attempting exactly-once delivery across SQL and an external provider.

Provider acceptance is recorded as acceptance, not delivery. Separate attempt
state and idempotency keys preserve evidence and reduce duplicate replay risk
for ambiguous outcomes.

## Consequences

### Positive

- Notification processing can recover from worker restarts.
- Repeated events do not create repeated simulated notification records.
- Provider failures and invalid messages are observable and dead-lettered.
- Email mode can be disabled while preserving submission behavior.

### Negative

- Exactly-once delivery is not possible across provider and SQL failures.
- Provider replay after an uncertain outcome can still create duplicates after
  provider idempotency expiry.
- Dead-lettered messages require operator review and controlled replay.
- No automatic email backfill is performed for existing submissions.

## Alternatives considered

### Exactly-once processing

Rejected because exactly-once delivery cannot be guaranteed across independent
Service Bus and external provider semantics.

### No deduplication

Rejected because retries and ambiguous publisher outcomes would create repeated
notifications and would make replay difficult to operate.

### Synchronous email from the Mortgage API

Rejected because it would make submission availability depend on an external
provider and would block the request until provider work completed.

