# ADR-0024: Bound bespoke deployment orchestration and evaluate azd / Aspire publish

- **Status:** Accepted; evaluation pending
- **Recorded:** 2026-12-20
- **Relevant areas:** Engineering and DevOps; related to ADR-0012, ADR-0013 and ADR-0016

## Context

The repository holds roughly 12,000 lines of bash and 1,000 lines of Python
across the deployment scripts in `infra/` and `infra/deployment/`, about
3,800 lines of Bicep and 12 GitHub workflows, against about 11,000 lines of
application C#. The scripts implement deployment-stack ownership, image
baselines and affected-app planning, DNS and certificate binding, classifier
training, cold/warm mode state, resource-group recovery and deletion safety
checks, each with a test harness under `infra/tests`.

This tooling works and is tested, but it is a second product maintained by
the same small team and is specific to this repository. Left unbounded, it
is the largest maintainability risk in the codebase.

## Decision

1. **Bound the bespoke scripts.** `infra/deployment/*.sh`, `infra/*.sh` and
   the lifecycle workflows accept bug fixes, security fixes and changes
   required by Azure or GitHub deprecations only. New deployment capabilities
   are implemented as Bicep modules, as configuration of an existing platform
   tool, or deferred until the evaluation below has concluded.
2. **Evaluate the Azure Developer CLI (`azd`) driven by Aspire's publish
   model** as the orchestration layer, keeping Bicep as the infrastructure
   language. The evaluation must answer, with evidence from a disposable
   environment:
   - whether `azd` provisioning and deployment can reproduce the cold and
     warm modes (ADR-0013), internal ingress for the APIs, the bootstrap job,
     the scheduled outbox recovery job and the KEDA scale rule;
   - how identity setup (Entra applications, managed identities, SQL users,
     role assignments) and deletion safety are expressed, and what remains
     as scripts;
   - whether affected-image planning and digest baselines are needed once
     `azd deploy` builds and tags images per service;
   - the operational cost of the migration against the maintenance cost of
     the current scripts, measured by the lines of bespoke code retired.
3. **Record the outcome as a new ADR** before any script is deleted. If the
   evaluation shows `azd` cannot meet the requirements, the fallback is to
   modularise the Bicep (`foundation.bicep` alone is about 1,160 lines) and
   reduce the scripts to a thin, documented pipeline, keeping the bound.

## Rationale

The scripts are correct today because the people who wrote them maintain
them. A platform tool exchanges bespoke knowledge for documented behaviour,
community support and upgrades maintained elsewhere. Aspire already describes
every service, database and queue in `PD.AppHost`; publishing that model
avoids describing the topology a second time in scripts. Bounding the scripts
before evaluating keeps the migration target stable while the evaluation runs.

## Consequences

### Positive

- The size of the bespoke tooling is capped from this date.
- The evaluation has concrete acceptance criteria tied to existing ADRs.
- Bicep, identities and security controls are retained regardless of outcome.

### Negative

- Operational improvements may wait for the evaluation.
- The evaluation itself costs engineering time and a disposable environment.
- Some requirements (DNS binding, classifier training, deletion safety) will
  likely remain scripted under any outcome.

## Alternatives considered

### Extend the scripts without a bound

Rejected: the growth rate and single-repository specificity make this the
most expensive option over time, despite the lowest immediate cost.

### Rewrite the orchestration in a general-purpose language

Rejected: it would reproduce the same bespoke surface in a different
language without removing the need for the evaluation.

### Adopt Terraform or Pulumi

Not chosen for evaluation: the infrastructure is already expressed in Bicep,
which the team knows and which the Azure Verified Modules programme supports;
changing the infrastructure language is unrelated to the orchestration
problem being addressed.
