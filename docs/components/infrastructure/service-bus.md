# Service Bus

## Purpose

Service Bus carries notification wake-up signals and submission notification
events.

| Queue | Sender | Receiver | Purpose |
| --- | --- | --- | --- |
| `outbox-wakeups` | Mortgage API | Outbox Publisher | Wake publisher from zero |
| `submission-notifications` | Outbox Publisher | Notifications Worker | Notification event |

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

Production or prototype monitoring must cover:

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
- Private endpoint and private DNS
- Disabled public network access
- Monitored reconciliation
- Poison-message and dead-letter runbooks
- Controlled replay
- Supplier and capacity objectives

