# Architecture Decision Records

This directory records the significant architecture and implementation decisions
for the PD Mortgages application. It is derived from the architecture,
deployment, security, testing, operations, and production-readiness documents
in this repository, together with the implemented solution and infrastructure
structure. These records were reconstructed retrospectively on the recorded
date, not recovered from formal approval minutes. Relevant areas and
alternatives describe inferred concerns and trade-offs, not verified historical
participants, votes or rejected proposals. Production targets still require
their own decisions and approvals.

The records are numbered in a logical reading order, from domain design through
implementation and operations; the numbers do **not** establish when the
choices were originally made. The initial set was renumbered to provide that
order. Append future decisions with a new number rather than renumbering
existing records, so established references remain stable.

## Status convention

- **Documented prototype choice**: describes an implemented or established
  prototype choice, not evidence of formal approval or live validation.
- **Proposed**: the decision is a target for bank production use, not an
  implemented guarantee.
- **Superseded**: a later ADR replaces this decision.

## Records

| ADR | Decision | Status |
| --- | --- | --- |
| [ADR-0001](0001-domain-driven-design.md) | Model mortgage rules around the domain | Documented prototype choice |
| [ADR-0002](0002-service-decomposition.md) | Separate mortgage, product, eligibility and notification responsibilities | Documented prototype choice |
| [ADR-0003](0003-boundary-layered-architecture.md) | Enforce explicit domain, application, transport and hosting boundaries | Documented prototype choice |
| [ADR-0004](0004-net-platform-and-aspire.md) | Use .NET, ASP.NET Core and .NET Aspire | Documented prototype choice |
| [ADR-0005](0005-mvc-web-and-internal-api.md) | Use server-rendered MVC web apps calling an internal Mortgage API | Documented prototype choice |
| [ADR-0006](0006-database-per-boundary.md) | Use separate database resources for independent ownership areas | Documented prototype choice |
| [ADR-0007](0007-document-and-session-persistence.md) | Use private Blob documents and a separate customer-session database | Documented prototype choice |
| [ADR-0008](0008-transactional-outbox.md) | Commit notification events in the mortgage transaction and publish through an outbox | Documented prototype choice |
| [ADR-0009](0009-notification-worker-at-least-once.md) | Process notifications asynchronously with retry and deduplication | Documented prototype choice |
| [ADR-0010](0010-identities-and-authentication.md) | Use Entra ID and managed identities with least-privilege application roles | Amended for customer identity by ADR-0022 |
| [ADR-0011](0011-security-controls.md) | Apply defense-in-depth controls appropriate to the prototype | Documented prototype choice |
| [ADR-0012](0012-azure-container-apps-and-bicep.md) | Deploy Container Apps and Azure data services from Bicep | Documented prototype choice |
| [ADR-0013](0013-cold-and-warm-deployment-modes.md) | Support cost-optimized cold and capacity-optimized warm deployment modes | Documented prototype choice |
| [ADR-0014](0014-observability-and-health.md) | Use structured logs, trace correlation, health endpoints and cautious dependency checks | Documented prototype choice |
| [ADR-0015](0015-migration-and-release-safety.md) | Separate migration histories and run migrations before application release | Documented prototype choice |
| [ADR-0016](0016-prototype-ci-cd.md) | Separate CI validation from manually triggered deployment | Documented prototype choice; orchestration frozen by ADR-0025 |
| [ADR-0017](0017-production-target-and-prototype-limitations.md) | Keep the Azure deployment explicitly prototype-scoped while documenting a production target | Documented prototype choice |
| [ADR-0018](0018-prototype-cost-bundle-and-production-replacements.md) | Bundle prototype cost savings and define their production replacements | Documented prototype choice |
| [ADR-0019](0019-staff-mediated-document-analysis.md) | Use staff-mediated document analysis suggestions | Documented prototype choice |
| [ADR-0020](0020-prototype-custom-domains.md) | Delegate a prototype DNS subdomain and use managed certificates | Superseded for DNS hosting by ADR-0021 |
| [ADR-0021](0021-cloudflare-prototype-dns.md) | Manage prototype public DNS in Cloudflare | Documented prototype choice |
| [ADR-0022](0022-customer-account-journey.md) | Link customer accounts before submission | Prototype implementation; partial live tenant validation |
| [ADR-0023](0023-submitted-application-corrections.md) | Correct submitted details with retained history and staff review | Documented prototype choice |
| [ADR-0024](0024-internal-service-authentication.md) | Standard HTTP resilience now; Entra roles for internal service calls next | Resilience implemented; Entra migration proposed |
| [ADR-0025](0025-delivery-tooling-strategy.md) | Freeze bespoke deployment orchestration and evaluate azd / Aspire publish | Decision recorded; evaluation pending |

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

