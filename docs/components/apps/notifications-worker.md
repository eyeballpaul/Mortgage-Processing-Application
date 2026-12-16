# Notifications Worker

## Purpose

The Notifications Worker receives submission events, deduplicates notifications
and records simulated or optional email delivery state.

- Azure app: `ca-pd-mortgage-notifications`
- Local Aspire name: `notifications-worker`
- Project: `PD.Notifications.Worker`

## Startup

1. Configure worker Serilog.
2. Validate mode and notifications settings.
3. When enabled, require notification SQL and Service Bus configuration.
4. Register notifications EF Core context.
5. In simulation mode, register the deduplication store.
6. In Resend mode, register Key Vault/Container App secret and HTTP sender.
7. Start the hosted receiver.

## Deployment

- No ingress
- 0-to-1 replica
- 0.25 CPU and 0.5 GiB prototype allocation
- Notification SQL private endpoint
- Managed identity queue receiver
- Optional Resend API key secret

## Scaling

The notification queue KEDA rule requests one replica for one queued message.
The worker runs from zero and should scale down after the queue is idle.

The prototype has not validated Azure scale behavior or live Resend delivery.

## Processing

Simulation mode records one notification row per event and completes the queue
message. Existing submissions are not backfilled.

Resend mode:

- records separate attempt and email state
- uses a daily attempt counter
- creates provider idempotency keys
- sends only to an operator-controlled inbox
- treats provider acceptance as acceptance, not proof of delivery
- dead-letters invalid or explicit failure cases

Email replay after uncertain provider outcomes can duplicate delivery.

## Authentication

- Notifications SQL managed identity
- Queue receive managed identity
- Separate scaler identity unavailable to app containers
- Optional Resend API key from Key Vault-backed Container App secret
- API key is never printed in logs

## Observability

- Structured processing and failure logs
- Event identifier and delivery state
- SQL notification deduplication state
- Queue delivery count and dead-letter status
- Provider acceptance identifier in Resend mode

Production requires queue-age, oldest event, dead-letter, retry and delivery
metrics and owned alerts. The optional HTTP 5xx alert does not monitor this
worker; no worker-specific alert is configured.

## Cost

- Worker compute
- Notification SQL
- Service Bus operations
- Optional Resend subscription/overage
- Log and alert ingestion
- Key Vault and private connectivity if adopted

## Recovery

- Messages can be retried and redelivered; pending outbox delivery is not
  guaranteed without an independent reconciliation mechanism
- Idempotent event deduplication
- Invalid messages and explicit failures go to dead letters
- Operator-controlled replay
- Production needs scheduled reconciliation and provider webhooks or state polling
- Inspect state before replay using the
  [notification recovery procedure](../../azure-advanced-deployment.md#monitoring-retries-and-cost)

## Known gaps

- No live Azure scale validation
- No customer recipient service
- No live provider delivery validation
- No provider bounce/rejection endpoint
- Dead letters require operator intervention

## Related decisions

- [ADR-0009](../../adr/0009-notification-worker-at-least-once.md)
- [ADR-0018](../../adr/0018-prototype-cost-bundle-and-production-replacements.md)

