# Outbox Publisher

## Purpose

The Outbox Publisher drains committed mortgage submission outbox records and
publishes notification events to Service Bus.

- Azure app: `ca-pd-mortgage-outbox-publisher`
- Local Aspire name: `outbox-publisher`
- Project: `PD.Mortgages.OutboxPublisher`

## Startup

1. Configure worker Serilog.
2. Require SQL and Service Bus configuration when publishing is enabled.
3. Register the Mortgage EF Core context.
4. Create managed-identity Service Bus client.
5. Start wake-up or polling hosted service.

In Azure, the wake-up queue triggers scale from zero.
An independent `job-pd-mortgage-outbox-recovery` runs the same publisher image
hourly in one-shot mode and drains eligible batches until none remain. A failed
execution is reported as failed; the next scheduled execution retries eligible
rows after their leases expire.
In local Aspire, a continuous or emulator-backed publisher polls approximately
every 30 seconds.

## Deployment

- No ingress
- 0-to-1 replica
- 0.25 CPU and 0.5 GiB prototype allocation
- Wake queue: `queue-outbox-wakeups`
- Notification queue: `queue-submission-notifications`
- SQL identity receives table-scoped `SELECT` and `UPDATE`
- Publisher identity receives queue sender/receiver roles
- The recovery job uses the publisher's SQL and notification sender identity;
  it does not need the wake-up receiver or scaler identity.
- The publisher app and recovery job share an owned deployment stack and image;
  publisher image releases update both.

## Scaling

The wake queue KEDA rule requests one replica for one queued wake-up.
Scale down to zero is after the queue becomes idle, but is not instant.

Live Azure scale behavior, permissions and isolation are not yet validated.

## Processing

1. Lease pending rows for five minutes.
2. Publish batches of up to 50.
3. Complete successful rows in SQL.
4. Retain or retry failed rows.

A crash after Service Bus send but before SQL publication can create duplicates.
Duplicate consumers must be idempotent.

## Authentication

- Azure SQL through the publisher managed identity
- Service Bus through Entra managed identity
- Pull identity is lifecycle `None` and unavailable to app containers
- Scaler identity is separate and namespace-broad

## Observability

- No HTTP health endpoint
- Structured worker logs
- Separate processing and failure logging
- Search for outbox event IDs and publisher exceptions
- Queue, oldest event and dead-letter metrics are required in production
- Inspect recovery job execution history and logs; no recovery-failure alert is configured.

The optional HTTP 5xx alert does not monitor this worker. There is no
configured oldest-unpublished-event, wake-up-loss or dead-letter alert.

## Cost

- Zero idle replica is intended to reduce compute
- Queue operations and SQL compute
- Wake-up and notification queue storage
- Log ingestion
- The hourly job can wake SQL, even when no events are pending.

Production needs independent reconciliation and may use scheduled or continuously
operated processing with its own cost.

## Recovery

- Wake-up loss does not delete SQL outbox rows
- The hourly job retries eligible pending rows; outages, failed executions and
  unexpired leases can delay recovery beyond an hour.
- Wake-up and SQL send are not atomic
- Avoid replay until published state and queue outcome are understood
- Inspect SQL pending rows and queue/worker state using the
  [notification recovery procedure](../../azure-advanced-deployment.md#monitoring-retries-and-cost)
  before a controlled retrigger or replay

## Known gaps

- Azure live scaling not validated
- Hourly recovery job execution is not yet validated in Azure
- No independent reconciliation alert
- No HTTP health surface
- Limited queue-age and oldest-event observability

## Related decisions

- [ADR-0008](../../adr/0008-transactional-outbox.md)
- [ADR-0018](../../adr/0018-prototype-cost-bundle-and-production-replacements.md)

