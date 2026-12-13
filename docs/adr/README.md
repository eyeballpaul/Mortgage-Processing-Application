# Architecture Decision Records

This directory records the significant architecture and implementation decisions
for the PD Mortgages application. It is derived from the architecture,
deployment, security, testing, operations, and production-readiness documents
in this repository, together with the implemented solution and infrastructure
structure.

## Status convention

- **Accepted**: the decision is implemented or established in the current prototype.
- **Proposed**: the decision is a target for bank production use, not an
  implemented guarantee.
- **Superseded**: a later ADR replaces this decision.

## Records

| ADR | Decision | Status |
| --- | --- | --- |
| [ADR-0001](0001-net-platform-and-aspire.md) | Use .NET, ASP.NET Core and .NET Aspire | Accepted |
| [ADR-0002](0002-boundary-layered-architecture.md) | Enforce explicit domain, application, transport and hosting boundaries | Accepted |
| [ADR-0003](0003-service-decomposition.md) | Separate mortgage, product, eligibility and notification responsibilities | Accepted |
| [ADR-0004](0004-database-per-boundary.md) | Use separate database resources for independent ownership areas | Accepted |
| [ADR-0005](0005-mvc-web-and-internal-api.md) | Use server-rendered MVC web apps calling an internal Mortgage API | Accepted |
| [ADR-0006](0006-identities-and-authentication.md) | Use Entra ID and managed identities with least-privilege application roles | Accepted |
| [ADR-0007](0007-transactional-outbox.md) | Commit notification events in the mortgage transaction and publish through an outbox | Accepted |
| [ADR-0008](0008-notification-worker-at-least-once.md) | Process notifications asynchronously with at-least-once semantics and idempotent deduplication | Accepted |
| [ADR-0009](0009-document-and-session-persistence.md) | Use private Blob documents and a separate customer-session database | Accepted |
| [ADR-0010](0010-azure-container-apps-and-bicep.md) | Deploy Container Apps and Azure data services from Bicep | Accepted |
| [ADR-0011](0011-cold-and-warm-deployment-modes.md) | Support cost-optimized cold and capacity-optimized warm deployment modes | Accepted |
| [ADR-0012](0012-migration-and-release-safety.md) | Separate migration histories and run migrations before application release | Accepted |
| [ADR-0013](0013-security-controls.md) | Apply defense-in-depth controls appropriate to the prototype | Accepted |
| [ADR-0014](0014-observability-and-health.md) | Use structured logs, trace correlation, health endpoints and cautious dependency checks | Accepted |
| [ADR-0015](0015-prototype-ci-cd.md) | Separate CI validation from manually triggered deployment | Accepted |
| [ADR-0016](0016-production-target-and-prototype-limitations.md) | Keep the Azure deployment explicitly prototype-scoped while documenting a production target | Accepted |
| [ADR-0017](0017-prototype-cost-bundle-and-production-replacements.md) | Bundle prototype cost savings and define their production replacements | Accepted |

## Primary source documents

- [Architecture](../architecture.md)
- [README](../../README.md)
- [Production readiness roadmap](../production-readiness-roadmap.md)
- [Azure deployment](../azure-advanced-deployment.md)
- [Deployment modes](../deployment-modes.md)
- [Security implementation](../SECURITY_IMPLEMENTATION_README.md)
- [Security hardening](../SECURITY_HARDENING.md)
- [Health checks](../HEALTH_CHECKS.md)
- [Logging and monitoring](../LOGGING_AND_MONITORING.md)
- [Backup and disaster recovery](../BACKUP_AND_DISASTER_RECOVERY.md)
- [CI/CD pipelines](../CI_CD_PIPELINES.md)
- [Database and API documentation](../API_DOCUMENTATION.md)

