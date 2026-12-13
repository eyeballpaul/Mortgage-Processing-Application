# Customer Web

## Purpose

The customer MVC application provides the fictional customer mortgage journey:
draft creation, wizard review, document upload and submission. It owns the
browser session actor and submission receipt for recovery.

- Azure app: `mortgages-web`
- Local Aspire name: `mortgages-web`
- Project: `PD.Mortgages.Customer.Web`
- Source namespace: `PD.Mortgages.Web`

## Runtime topology

### Local Aspire

- SQL Server distributed session cache in `customer-sessions`
- Development-only credential to the Mortgage API
- Local document files owned by the Mortgage API
- Product and Eligibility calls stay internal to the Aspire network
- Aspire applies session migrations on startup

### Azure prototype

- Public HTTPS Container App ingress
- Shared Container Apps environment
- SQL session database through a private endpoint
- Data Protection keys in a dedicated Blob container
- Managed identity with the customer session and API identities
- Calls the internal Mortgage API

### Proposed production

- Approved edge/WAF in front of a private origin
- Distributed protected session store or approved customer identity design
- Warm capacity based on measured load
- Central session and abuse telemetry
- Distributed rate limiting and bot controls

## Dependencies

- Mortgage API
- `customer-sessions` Azure SQL database
- Customer Data Protection Blob container
- Microsoft Entra only for API workload identity, not customer account sign-in

## Startup

1. Configure Serilog and optional OpenTelemetry export.
2. Add MVC, rate limiters, Problem Details and Azure Blob Data Protection.
3. Choose Memory, SQL or Redis session provider.
4. Apply SQL session migrations only if `Session:RunMigrationsOnStartup` is true.
5. Configure the typed Mortgage API client.
6. Register health checks.
7. Build and start middleware in correlation, telemetry, session and authorization order.

Out-of-process session SQL is not queried by platform liveness or readiness.
The app bypasses session middleware for health endpoints.

## Deployment

- Container image built by the deployment workflow
- Parameters in `infra/apps/mortgages-web.bicep`
- Public external ingress
- One active revision
- Registry pulls use the separate image-pull identity
- Deployment waits for public readiness in on-demand workflows

## Scaling

- Cold: minimum 0 replicas
- Warm: minimum 1 replica
- Cold maximum: 1 by the current web app configuration
- Warm maximum: 2
- 300 dynamic requests per minute are shared by all visitors on each replica
- Static requests bypass the dynamic limiter

Cold startup and SQL resume add variable delays. Warm replicas reduce app
cold starts but do not guarantee response time or warm SQL. Measure the actual
deployment rather than relying on an estimated startup time.

## Authentication

Customers are anonymous. A random server-side session actor owns drafts.
The customer app obtains a managed identity token and calls the Mortgage API
with the `MortgageCustomer` application role.

Development uses a process-scoped customer credential. It is rejected outside
Development. Browser-supplied identity or role headers are not accepted.

## Authorization

- Customer session owns its draft and document operations
- Submitted applications cannot be reopened through customer routes
- Submission is idempotent for the same owner, attempt key and application version
- A 24-hour receipt exposes only a reference and submission time
- Five application starts per observed IP per ten minutes per replica
- Ten dependency checks per observed IP per minute per replica

## Health and observability

| Endpoint | Current behavior |
| --- | --- |
| `/health/live` | Process-only ASP.NET health response; no SQL |
| `/health/ready` | Process-only ASP.NET health response; no SQL |
| `/health/dependencies` | Operator key; Mortgage API dependencies |
| `/health/deep` | Operator key; session store and Mortgage API deep checks |

Application logs include service name, route, status, duration and trace IDs.
Avoid applicant data and secrets in log fields.

Optional OTLP export sends 10% sampled root traces when configured.

## Alerting

The optional shared Azure scheduled query detects more than four matching
HTTP 5xx logs across apps in five minutes; it is not customer-specific.
It does not detect:

- failed deep dependency checks
- staff sign-in failures
- document upload reconciliation problems
- logging outage

Production requires independent synthetic customer journeys and availability,
latency and replica alerts.

## Cost

- Container compute in cold or warm mode
- Shared environment cost
- SQL session database consumption
- Blob requests and Data Protection key storage
- Log Analytics ingestion
- Optional OTLP collector and 5xx alert
- Deep checks can wake SQL and dependencies

Production replacements include warm capacity, distributed abuse protection,
private origin, and centrally retained telemetry.

## Recovery

- Losing the customer session prevents draft and receipt recovery
- Existing cookies and sessions depend on Data Protection key and SQL continuity
- Session cache data is not mortgage application data
- Database backup and restore must preserve the selected session data lifecycle

## Operational runbook

- Use the supported [prototype workflows](../../AZURE_PROTOTYPE_GUIDE.md#run-the-workflows)
  and review [mode settings](../../deployment-modes.md);
  do not use the legacy warm/cold workflows
- Check `/health/live` and `/health/ready`
- Use `/health/deep` only with the operator key
- Search `ContainerAppConsoleLogs_CL` by trace ID
- Rotate session secrets or Data Protection only in a maintenance plan
- Delete prototype resources only after checking for required session or draft data

## Known gaps

- In-process rate limiting is replica-local
- Session cache and Data Protection availability are not evidence of end-to-end
  customer availability
- Public ingress is not a production WAF boundary
- Anonymous account recovery is not an approved customer identity model
- Staff-to-customer journey validation is incomplete

## Related decisions

- [ADR-0005](../../adr/0005-mvc-web-and-internal-api.md)
- [ADR-0006](../../adr/0006-identities-and-authentication.md)
- [ADR-0009](../../adr/0009-document-and-session-persistence.md)
- [ADR-0011](../../adr/0011-cold-and-warm-deployment-modes.md)
- [ADR-0014](../../adr/0014-observability-and-health.md)

