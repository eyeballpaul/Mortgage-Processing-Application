# Products API

## Purpose

The Products API owns the fictional product catalog and calculates eligibility
terms used by mortgage flows.

- Azure app: `products-api`
- Local Aspire name: `products-api`
- Project: `PD.Products.Api`

## Dependencies

- `products` SQL database
- Mortgage API caller
- Products application/domain/infrastructure projects

## Startup

1. Configure Serilog and optional tracing.
2. Validate SQL and product API key outside Development/Test.
3. Configure CORS, security headers and rate limiting.
4. Apply the Products database migrations.
5. Register Product catalog services.
6. Start HTTP middleware and controllers.

## Deployment

- Internal app-level ingress
- Shared Container Apps environment
- Products managed identity
- Private SQL endpoint
- API key header `X-Product-Service-Key`
- 0-to-2 replicas cold, 1-to-3 warm

## Scaling

Liveness and readiness are process-oriented. SQL is not checked by platform
probes. Cold-to-warm behavior matches the common Container App mode.

The Mortgage API sends ten-second total timeout across retries.

## Authentication

- Azure runtime uses the Products managed identity for SQL
- Mortgage API calls use a shared API key of at least the configured strength
- Key rotation requires coordinated update of Mortgage and Products
- Standalone local processes require matching configuration

## Health and observability

| Endpoint | Behavior |
| --- | --- |
| `/health/live` | Process only |
| `/health/ready` | Ready tag |
| `/health/deep` | Product catalog check |

Log correlation IDs propagate from Mortgage API and HTTP middleware.

## Cost

- Container compute
- `products` SQL database
- Private endpoint and DNS
- Logging and optional tracing

## Production changes

- Rotate keys without overlapping service support or use managed identity
- Use bank-approved service authorization
- Add catalog metrics and stale-data alerts
- Load-test catalog requests and SQL capacity
- Define catalog change and snapshot compatibility procedures

## Related decisions

- [ADR-0003](../../adr/0003-service-decomposition.md)
- [ADR-0004](../../adr/0004-database-per-boundary.md)
- [ADR-0013](../../adr/0013-security-controls.md)

