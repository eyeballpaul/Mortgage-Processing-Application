# Documentation index

The application is a **fictional-data prototype**, not a production mortgage
service. Actual Azure behavior and recovery must be verified before relying on
them. The [productionisation roadmap](production-readiness-roadmap.md) records
the major gaps.

## Get started

- [Quick start](../QUICK_START_GUIDE.md) and [local Aspire setup](../README.md#local-development-with-aspire)
- [Architecture and runtime boundaries](architecture.md)
- [Component operations catalog](components/README.md)
- [Architecture decision records](adr/README.md)
- [Submitted-application correction workflow](components/apps/staff-web.md#correcting-submitted-details)
- [Document analysis component operations](components/infrastructure/document-intelligence.md)

## Azure and operations

1. [First-time Azure, Entra and GitHub setup](azure-setup-from-scratch.md)
2. [One-time on-demand workflow setup](azure-on-demand-setup.md)
3. [Create, change and delete the prototype](AZURE_PROTOTYPE_GUIDE.md)
4. [Advanced deployment and troubleshooting](azure-advanced-deployment.md)

Additional references: [deployment procedures](DEPLOYMENT_PROCEDURES.md),
[CI/CD](CI_CD_PIPELINES.md), [cold and warm modes](deployment-modes.md),
[configuration variables](../infra/DEPLOYMENT_VARIABLES.md),
[cost management](COST_MANAGEMENT_GUIDE.md), [health checks](HEALTH_CHECKS.md),
[logging and monitoring](LOGGING_AND_MONITORING.md),
[incident response](INCIDENT_RESPONSE.md), and
[backup and recovery](BACKUP_AND_DISASTER_RECOVERY.md).

## Development and security

- [API reference](API_DOCUMENTATION.md)
- [Tests and validation](../tests/README.md)
- [Prototype security boundaries](SECURITY_HARDENING.md)
- [Report a security issue](../SECURITY.md)
- [Productionisation roadmap](production-readiness-roadmap.md)

Component pages describe the implemented prototype and explicitly distinguish
proposed production controls. The repository and Azure deployment configuration
remain authoritative for exact settings.
