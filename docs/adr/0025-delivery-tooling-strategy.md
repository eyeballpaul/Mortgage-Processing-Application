# ADR-0025: Freeze bespoke deployment orchestration and evaluate azd / Aspire publish

- **Status:** Decision recorded; evaluation not yet performed
- **Recorded:** 2026-12-20
- **Relevant areas:** Engineering and DevOps; amends ADR-0012, ADR-0013 and ADR-0016

## Context

Delivery tooling has grown faster than the application. On the date of this
record the repository holds roughly 12,300 lines of bash and 1,000 lines of
Python across 26 deployment scripts, 3,800 lines of Bicep and 12 GitHub
workflows, against about 11,200 lines of application C#. The scripts
implement their own deployment-stack ownership, image baselines and
affected-app planning, DNS and certificate binding, classifier training,
cold/warm mode state, resource-group recovery and deletion safety checks,
each with a hand-written test harness under `infra/tests`.

This tooling works and is tested, but it is a second product maintained by
the same small team, it is specific to this repository, and every new
operational feature so far has been added to it rather than to a platform
tool. The architecture review of 20 December 2026 identified it as the
largest maintainability risk after the shared-source and domain-event issues
that have since been addressed.

## Decision

1. **Freeze new orchestration features in the bespoke scripts.** From this
   record, `infra/deployment/*.sh`, `infra/*.sh` and the lifecycle workflows
   accept bug fixes, security fixes and changes required by Azure or GitHub
   deprecations only. New deployment capabilities must be implemented as
   Bicep modules, as configuration of an existing platform tool, or deferred
   until the evaluation below has concluded.
2. **Evaluate replacing the orchestration with the Azure Developer CLI
   (`azd`) driven by Aspire's publish model**, keeping Bicep as the
   infrastructure language. The evaluation must answer, with evidence from a
   disposable environment:
   - whether `azd` provisioning and deployment can reproduce the cold and
     warm modes (ADR-0013), internal ingress for the APIs, the bootstrap job,
     the scheduled outbox recovery job and the KEDA scale rule;
   - how identity setup (Entra applications, managed identities, SQL users,
     role assignments) and deletion safety are expressed, and what remains
     as scripts;
   - whether affected-image planning and digest baselines are still needed
     once `azd deploy` builds and tags images per service;
   - the operational cost of the migration against the maintenance cost of
     the current scripts, measured by the lines of bespoke code retired.
3. **Record the outcome as a superseding ADR** before any script is deleted.
   If the evaluation shows `azd` cannot meet the requirements, the fallback
   is to modularise the Bicep (`foundation.bicep` alone is 1,160 lines) and
   reduce the scripts to a thin, documented pipeline, keeping the freeze.

## Rationale

The scripts are correct today because the people who wrote them are still
here. A platform tool exchanges bespoke knowledge for documented behaviour,
community support and upgrades maintained elsewhere. Aspire already
describes every service, database and queue in `PD.AppHost`; publishing that
model avoids describing the topology a second time in scripts.

Freezing before evaluating prevents the migration target from moving while
the evaluation runs, and stops the maintenance burden growing in the meantime.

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

### Continue extending the scripts

Rejected: the growth rate and single-repository specificity make this the
most expensive option over time, even though it has the lowest immediate cost.

### Rewrite the orchestration in a general-purpose language now

Rejected: it would reproduce the same bespoke surface in a different
language without removing the need for the evaluation.

### Adopt Terraform or Pulumi

Not chosen for evaluation: the infrastructure is already expressed in Bicep,
which the team knows and which the Azure Verified Modules programme supports;
changing the infrastructure language is unrelated to the orchestration
problem being addressed.
