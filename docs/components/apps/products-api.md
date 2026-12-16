# Products API

## Purpose

The Products API owns the fictional product catalog and calculates eligibility
terms used by mortgage flows.

- Azure app: `ca-pd-mortgage-products-api`
- Local Aspire name: `products-api`
- Project: `PD.Products.Api`

## Dependencies

- Products SQL database (`sqldb-products` in Azure; `products` locally)
- Mortgage API caller
- Products application/domain/infrastructure projects

## Startup

1. Configure Serilog and optional tracing.
2. Validate SQL and product API key outside Development/Test.
3. Configure CORS, security headers and rate limiting.
4. Apply Products migrations only when startup migrations are enabled; Azure
   disables them and uses the bootstrap job.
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
The optional shared 5xx alert is not a catalog availability or stale-data
alert. No component-specific metrics exporter or alert is configured.

## Cost

- Container compute
- `sqldb-products` Azure SQL database
- Private endpoint and DNS
- Logging and optional tracing

## Production changes

- Add overlapping key support for rotation or replace shared keys with managed identity
- Use bank-approved service authorization
- Add catalog metrics and stale-data alerts
- Load-test catalog requests and SQL capacity
- Define catalog change and snapshot compatibility procedures

## Operator procedure

Inspect the app revision, logs by trace ID and internal readiness. The deep
catalog check can query SQL and wake it. If calls return 401, verify the
Products and Mortgage API keys match without exposing either key. If SQL fails,
check free allowance, network and managed-identity permissions. Review
migrations and catalog snapshot compatibility before release or rollback; see
[deployment procedures](../../DEPLOYMENT_PROCEDURES.md). Production needs
owned latency, stale-catalog, SQL and synthetic-journey alerts.

## Related decisions

- [ADR-0001](../../adr/0001-domain-driven-design.md)
- [ADR-0002](../../adr/0002-service-decomposition.md)
- [ADR-0006](../../adr/0006-database-per-boundary.md)
- [ADR-0011](../../adr/0011-security-controls.md)

