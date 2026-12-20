# Architecture Decision Records

This directory records the architecture and implementation decisions for the
PD Mortgages prototype: what was decided, why, the alternatives considered and
the consequences. Each record describes the system as built in this
repository. Production targets require their own decisions and approvals.

The records are numbered in a logical reading order, from domain design
through implementation and operations. Append new decisions with the next
number rather than renumbering existing records, so references remain stable.

## Status convention

- **Accepted**: the decision is implemented in this repository. It is not
  evidence of formal approval or of live production validation.
- **Proposed**: the decision is a target, not an implemented guarantee.
- **Accepted; evaluation pending**: the decision is in force and commits the
  team to an evaluation whose outcome will be recorded in a new ADR.

## Records

| ADR | Decision | Status |
| --- | --- | --- |
| [ADR-0001](0001-domain-driven-design.md) | Model mortgage rules around the domain | Accepted |
| [ADR-0002](0002-service-decomposition.md) | Separate mortgage, product, eligibility and notification responsibilities | Accepted |
| [ADR-0003](0003-boundary-layered-architecture.md) | Enforce explicit domain, application, transport and hosting boundaries | Accepted |
| [ADR-0004](0004-net-platform-and-aspire.md) | Use .NET, ASP.NET Core and .NET Aspire | Accepted |
| [ADR-0005](0005-mvc-web-and-internal-api.md) | Use server-rendered MVC web apps calling an internal Mortgage API | Accepted |
| [ADR-0006](0006-database-per-boundary.md) | Use separate database resources for independent ownership areas | Accepted |
| [ADR-0007](0007-document-and-session-persistence.md) | Use private Blob documents and a separate customer-session database | Accepted |
| [ADR-0008](0008-transactional-outbox.md) | Raise domain events and publish them through a transactional outbox | Accepted |
| [ADR-0009](0009-notification-worker-at-least-once.md) | Process notifications asynchronously with retry and deduplication | Accepted |
| [ADR-0010](0010-identities-and-authentication.md) | Use Entra ID and managed identities with least-privilege application roles | Accepted |
| [ADR-0011](0011-security-controls.md) | Apply defense-in-depth controls appropriate to the prototype | Accepted |
| [ADR-0012](0012-azure-container-apps-and-bicep.md) | Deploy Container Apps and Azure data services from Bicep | Accepted |
| [ADR-0013](0013-cold-and-warm-deployment-modes.md) | Support cost-optimized cold and capacity-optimized warm deployment modes | Accepted |
| [ADR-0014](0014-observability-and-health.md) | Use structured logs, trace correlation, health endpoints and cautious dependency checks | Accepted |
| [ADR-0015](0015-migration-and-release-safety.md) | Separate migration histories and run migrations before application release | Accepted |
| [ADR-0016](0016-prototype-ci-cd.md) | Separate CI validation from manually triggered deployment | Accepted |
| [ADR-0017](0017-production-target-and-prototype-limitations.md) | Keep the Azure deployment explicitly prototype-scoped while documenting a production target | Accepted |
| [ADR-0018](0018-prototype-cost-bundle-and-production-replacements.md) | Bundle prototype cost savings and define their production replacements | Accepted |
| [ADR-0019](0019-staff-mediated-document-analysis.md) | Use staff-mediated document analysis suggestions | Accepted |
| [ADR-0020](0020-prototype-custom-domains.md) | Manage prototype public DNS in Cloudflare with managed certificates | Accepted |
| [ADR-0021](0021-customer-account-journey.md) | Link customer accounts before submission | Accepted |
| [ADR-0022](0022-submitted-application-corrections.md) | Correct submitted details with retained history and staff review | Accepted |
| [ADR-0023](0023-internal-service-authentication.md) | Standard HTTP resilience on every hop; Entra roles for internal service calls | Accepted (resilience); Proposed (Entra roles) |
| [ADR-0024](0024-delivery-tooling-strategy.md) | Bound bespoke deployment orchestration and evaluate azd / Aspire publish | Accepted; evaluation pending |

## Primary source documents

- [Architecture](../architecture.md)
- [README](../../README.md)
- [Production readiness roadmap](../production-readiness-roadmap.md)
- [Azure deployment](../azure-advanced-deployment.md)
- [Deployment modes](../deployment-modes.md)
- [Security hardening](../SECURITY_HARDENING.md)
- [Health checks](../HEALTH_CHECKS.md)
- [Logging and monitoring](../LOGGING_AND_MONITORING.md)
- [Backup and disaster recovery](../BACKUP_AND_DISASTER_RECOVERY.md)
- [CI/CD pipelines](../CI_CD_PIPELINES.md)
- [API documentation](../API_DOCUMENTATION.md)
