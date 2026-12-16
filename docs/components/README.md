# Component Operations Catalog

This catalog describes one deployed component or resource at a time. It is
intended as the first page for deployment, startup, authentication, scaling,
observability and cost questions.

Use the [ADR index](../adr/README.md) for the rationale behind repeated
architecture decisions. Use this catalog for the exact behavior and operations
of each component.

## Page convention

Each component page documents:

- Purpose and ownership
- Local and Azure runtime
- Dependencies
- Deployment and startup
- Authentication and authorization
- Scaling and cold/warm behavior
- Health checks and observability
- Alerting and runbooks
- Prototype configuration
- Production requirements
- Cost implications
- Known gaps

## Deployable applications

| Component | Runtime name | Main responsibility |
| --- | --- | --- |
| [Customer Web](apps/customer-web.md) | `ca-pd-mortgage-customer-web` | Customer draft, review and submission journey |
| [Staff Web](apps/staff-web.md) | `ca-pd-mortgage-staff-web` | Staff sign-in and application operations |
| [Mortgage API](apps/mortgage-api.md) | `ca-pd-mortgage-api` | Mortgage application, audit, documents and submissions |
| [Products API](apps/products-api.md) | `ca-pd-mortgage-products-api` | Product catalog and terms |
| [Eligibility API](apps/eligibility-api.md) | `ca-pd-mortgage-eligibility-api` | Stateless indicative eligibility demonstration |
| [Outbox Publisher](apps/outbox-publisher.md) | `ca-pd-mortgage-outbox-publisher` | Leases and publishes SQL outbox events |
| [Notifications Worker](apps/notifications-worker.md) | `ca-pd-mortgage-notifications` | Processes notification events and optional email |
| [Database Bootstrap Job](apps/database-bootstrap.md) | `job-pd-mortgage-db-bootstrap` | Privileged SQL setup and migrations |

## Infrastructure component types

| Component type | Resource or instances |
| --- | --- |
| [Container App](infrastructure/container-app.md) | Web, API, publisher and worker |
| [Container Apps Environment](infrastructure/container-apps-environment.md) | Shared prototype environment |
| [Azure SQL](infrastructure/azure-sql.md) | `sqldb-mortgages`, `sqldb-products`, `sqldb-customer-sessions`, `sqldb-notifications` |
| [Blob Storage](infrastructure/blob-storage.md) | Documents and Data Protection keys |
| [Azure Document Intelligence](infrastructure/document-intelligence.md) | Staff-triggered classification and extraction plus fictional classifier training |
| [Service Bus](infrastructure/service-bus.md) | Wake-up and notification queues |
| [Container Registry](infrastructure/container-registry.md) | Container images |
| [Public DNS and certificates](infrastructure/public-dns.md) | Optional Cloudflare DNS records and web hostnames |
| [Log Analytics and Monitoring](infrastructure/monitoring.md) | Logs, traces, health and alerts |
| [Managed Identity and Key Vault](infrastructure/identity-and-secrets.md) | Workload identities, service keys and optional Resend secret |

## Cross-reference rules

- Prototype values are implemented in Bicep or application code.
- Production target values describe work required before real use; they are not
  evidence that Azure currently implements them.
- A component may have more than one user-visible lifecycle. For example,
  cold/warm behavior is an app setting, while SQL pause behavior is a database
  setting and can make all apps unavailable.
- Component pages must not hide unresolved live validation. Mark behavior as
  implemented, documented, or not yet live-validated.

