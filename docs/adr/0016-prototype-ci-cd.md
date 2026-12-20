# ADR-0016: Separate Continuous Validation from Manual Deployment

- **Status:** Documented prototype choice; new orchestration features frozen by [ADR-0025](0025-delivery-tooling-strategy.md)
- **Recorded:** 2026-12-13
- **Relevant areas:** Engineering and DevOps

## Context

The repository contains build, test, infrastructure and image deployment
workflows. Automatically deploying every push could mutate Azure resources
during a prototype CI cycle or deploy a change that passed compilation but
failed a required manual review.

## Decision

Use GitHub Actions for continuous validation:

- build and test on push and pull request;
- run architecture and application tests;
- validate infrastructure and vulnerability checks;
- do not build images or change Azure resources on ordinary push/PR runs.
  A manual `main` run can build all images and save a plan for operator review,
  or build one app image without a plan. The digest manifest is saved as a
  GitHub artifact; the images are in Azure Container Registry. This does not
  deploy app changes.

Use separate manually triggered workflows to:

- verify the current main branch has passed CI;
- reconcile foundation infrastructure;
- build only affected container images;
- run bootstrap when required;
- reconcile application deployment stacks in dependency order;
- remove obsolete managed resources explicitly.

Deployment release markers and image digests are compared against the existing
baseline. Unknown baselines are rebuilt rather than assumed compatible.
GitHub creation records verified image baselines. It does not infer a
foundation migration marker, so the first reconciliation can rerun bootstrap.
Local interactive creation retains the conservative mutable-tag path. Deletion
continues to remove the registry.

## Rationale

This separation gives pull requests and main commits a deterministic validation
gate while leaving Azure mutation under an operator-triggered release process.
It is appropriate for a prototype where Entra, identities and secrets require
controlled setup.

The manual workflow can build only changed images and can reconcile
infrastructure and migrations before application rollout.

## Consequences

### Positive

- Ordinary push/PR validation does not alter Azure infrastructure; manual CI
  image builds can write images to the registry.
- Pull request changes receive build, test and vulnerability feedback.
- Operators can review a deployment intent before mutation.
- Commit and image markers make reconciliation auditable.

### Negative

- Push does not itself provide continuous deployment.
- An operator-triggered workflow and the necessary setup are required for release;
  formal approval is not established by that fact alone.
- Existing infrastructure baselines and stacks need careful ownership.
- The current pipeline is not a production segregated build and deploy system.

## Alternatives considered

### Deploy on every push

Rejected because Azure mutation is not safe for a prototype with external
identity setup and potentially destructive stack reconciliation.

### Fully private and separately governed pipeline

This is the intended production target but is not implemented as a bank
landing-zone pipeline. The roadmap requires environment separation, protected
branches, change approval and artifact provenance.

## Production gaps

The prototype workflow should not be used as evidence of peer review,
production approval, separation of duties or immutable artifact provenance.
Those controls require a bank-approved secure SDLC.

