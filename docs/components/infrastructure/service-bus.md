# Service Bus

## Purpose

Service Bus carries notification wake-up signals and submission notification
events.

| Queue | Sender | Receiver | Purpose |
| --- | --- | --- | --- |
| `queue-outbox-wakeups` | Mortgage API | Outbox Publisher | Wake publisher from zero |
| `queue-submission-notifications` | Outbox Publisher | Notifications Worker | Notification event |

## Prototype

- Basic tier
- Public endpoint
- Managed identity authentication
- SAS authentication disabled
- TLS 1.2 minimum
- 14-day message retention
- Maximum delivery count 10
- Expired messages dead-lettered
- No Private Link

## Authentication and authorization

- Mortgage API sender access for wake-up
- Publisher sender/receiver access
- Worker queue receiver
- Scaler namespace identity for KEDA
- Scaler lifecycle `None` in app containers

The scaler identity is broader than the worker or publisher identities.

## Scaling

One queued message is the prototype KEDA target for both queues.
The publisher and worker scale from 0 to 1.
The publisher and worker scale behavior has not been live-validated in Azure.

## Observability

No dedicated queue or dead-letter alert is configured. Production monitoring
must cover:

- Queue depth
- Active/dead-letter message counts
- Oldest message age
- Delivery failures
- KEDA scaler errors
- Publish and receive identity failures

## Cost

- Basic tier operation charges
- Queue storage and retention
- Private endpoint unavailable
- Log and alert ingestion

## Production replacement

- Standard/Premium or an approved equivalent
- Premium tier with private endpoint and private DNS if Private Link is required,
  or an approved equivalent
- Disabled public network access
- Monitored reconciliation
- Poison-message and dead-letter runbooks
- Controlled replay
- Supplier and capacity objectives

## Operator procedure

Inspect active and dead-letter counts, publisher and worker logs and pending
SQL outbox state. A missing wake-up can leave a committed row pending. Fix the
underlying problem and check publication/delivery state before retriggering or
replaying; a resend may create duplicates and leaves the original dead-lettered
message until explicitly removed. See the
[notification runbook](../../azure-advanced-deployment.md#monitoring-retries-and-cost).
Deletion removes the queues and messages. An hourly job attempts reconciliation;
production needs owned alerts and verified recovery objectives.

