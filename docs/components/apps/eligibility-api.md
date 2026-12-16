# Eligibility API

## Purpose

The Eligibility API owns the fictional stateless indicative eligibility rules.
It does not contact a credit bureau and does not make a real lending decision.

- Azure app: `ca-pd-mortgage-eligibility-api`
- Local Aspire name: `eligibility-api`
- Project: `PD.Eligibility.Api`

## Dependencies

- Mortgage API caller
- No Azure SQL database

## Startup

1. Configure Serilog and optional tracing.
2. Validate a shared Eligibility API key of at least 32 characters.
3. Register stateless eligibility service and health checks.
4. Start HTTP middleware and route mapping.

## Deployment

- Internal app-level ingress
- Shared Container Apps environment
- No data database
- Distinct API key shared only with Mortgage API
- 0-to-2 replicas cold, 1-to-3 warm

## Scaling

The API has no database startup dependency. Cold/warm replica behavior still
depends on Container Apps environment and HTTP workload rules.

The Mortgage API uses a ten-second timeout with no automatic Eligibility retry.

## Authentication

All `/api` routes require `X-Eligibility-Service-Key`.
Comparison uses fixed-time byte comparison to reduce timing leakage.
Key rotation requires a maintenance window because overlapping keys are not
supported.

## Health and observability

| Endpoint | Behavior |
| --- | --- |
| `/health/live` | Process only |
| `/health/ready` | Ready predicate |
| `/health/deep` | Deep tag |

Correlation IDs are included in HTTP and log context.
The API registers no dependency health checks, so deep health does not prove a
valid assessment. The optional shared 5xx alert is not specific to this API;
there is no configured per-rule, latency or availability alert or metrics
exporter.

## Cost

- Container compute
- Shared environment
- No SQL database
- Optional logs and tracing

## Production changes

Replace demonstration rules under model-risk, lending, conduct and governance
processes. Add rule/version evidence, explainability, human review and
correction paths. Never treat this component as real lending decisioning.

## Operator procedure

Check the app revision and internal readiness, then inspect logs by trace ID.
If Mortgage API calls return 401, verify matching service keys without exposing
them; rotate both sides in a maintenance window. For timeouts, check replicas
and internal connectivity before retrying. Follow
[deployment procedures](../../DEPLOYMENT_PROCEDURES.md). Production needs
owned latency, error and synthetic assessment alerts, measured capacity and a
governed rule release and rollback process.

## Related decisions

- [ADR-0002](../../adr/0002-service-decomposition.md)
- [ADR-0011](../../adr/0011-security-controls.md)

