# ADR-0012: Deploy Azure Resources with Container Apps and Bicep

- **Status:** Documented prototype choice
- **Recorded:** 2026-12-13
- **Relevant areas:** Platform and DevOps engineering

## Context

The Azure prototype must create and delete a complete fictional environment
predictably, provision identities and private data access, and support container
deployments and background workers. The environment is intended for demonstrations,
not for production use.

## Decision

Use:

- Azure Container Apps for web apps, APIs, publisher and notification worker;
- Azure Bicep for infrastructure as code;
- Azure deployment stacks or reconciliation workflows to own application and
  foundation resources;
- a dedicated prototype resource group;
- Azure SQL, private Blob Storage, private endpoints, private DNS, Container
  Registry and Service Bus;
- managed identities and Entra applications for runtime and deployment access.

The shared Container Apps environment and public web ingress are intentional
prototype choices. Internal-ingress APIs are reachable only from the shared
Container Apps environment, not directly from the public internet.

## Rationale

Container Apps provide serverless container hosting and scale-to-zero behavior
without the operational cost of Kubernetes. Bicep makes Azure topology and
permissions reviewable and reproducible.

The prototype also uses deployment stacks to track owned resources and remove
obsolete application resources. This supports repeated lifecycle operations:
fresh bootstrap, resource-group recovery, create, release and delete.

## Consequences

### Positive

- Repeatable lifecycle automation.
- Container hosting for independently deployed applications.
- Private SQL and Blob access.
- Scale-to-zero options for cost control.
- Resource ownership makes stale application stacks removable.

### Negative

- A shared environment is not a production isolation boundary.
- Public registry and Service Bus endpoints remain in the prototype.
- App-level internal ingress does not replace network segmentation.
- Scale-from-zero and queue scaling require live validation.
- Deployment cleanup can leave an environment partially modified if deletion
  fails.

## Alternatives considered

### Azure Kubernetes Service

Rejected because cluster operations and its network/control-plane cost exceed
the prototype requirements.

### Azure App Service

It could host these applications but would add less support for worker and
scale-to-zero container patterns than Container Apps.

### Terraform

Bicep was selected because the target is Azure and the repository already
uses Azure deployment tooling and resource semantics.

## Scope limitation

The implementation is not a production landing-zone design. The roadmap
requires an approved bank network, WAF edge, private messaging, workload
profiles or private origins and independently governed recovery.

