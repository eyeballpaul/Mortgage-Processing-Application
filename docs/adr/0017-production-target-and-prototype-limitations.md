# ADR-0017: Keep the Prototype Explicitly Separate from the Production Target

- **Status:** Documented prototype choice
- **Recorded:** 2026-12-13
- **Relevant areas:** Architecture and product leadership

## Context

The repository provides a useful mortgage demonstration and many production
readiness patterns, but it does not satisfy all security, resilience,
operational, regulatory or recoverability requirements of a real bank
service. Some diagrams and documents describe a proposed future deployment.

## Decision

Treat the implemented Azure deployment as a development and interview
prototype that uses fictional data only. Do not represent its public ingress,
cost safeguards or in-process controls as a production security boundary or
service-level commitment.

Maintain a separate proposed production target that includes:

- approved Azure landing-zone and environment separation;
- Front Door or an equivalent managed WAF edge;
- private workload origins and private Service Bus connectivity;
- controlled egress and private DNS;
- managed-device, MFA and Conditional Access workforce access;
- warm capacity based on agreed availability objectives;
- central monitoring and SIEM;
- protected backups and tested regional recovery;
- controlled delivery and an independent, monitored outbox reconciliation path;
- secure SDLC, approved release, provenance and formal assurance evidence.

The production target is architectural guidance, not a second implemented
deployment.

## Rationale

Explicit status prevents an operator or stakeholder from assuming that private
endpoints, a health check or SQL backup configuration satisfies the complete
control set. It also preserves the useful prototype foundations while making
remaining work visible.

This separation reduces the risk of accidental real-data use and gives the bank
space to complete threat modeling, privacy assessment, supplier review and
operational-resilience work.

## Consequences

### Positive

- The repository clearly distinguishes implemented and proposed controls.
- Prototype cost choices are not marketed as production availability.
- Remaining work is represented as an accountable production readiness roadmap.
- Teams can reuse application boundaries while changing networking and operations.

### Negative

- The prototype is not suitable for real mortgage decisions or customer data.
- Public staff ingress and public Basic Service Bus or registry endpoints remain.
- Scale-from-zero and single-region behavior are not production guarantees.
- Some production controls add significant recurring cost.

## Alternatives considered

### Present the prototype as production-ready

Rejected because it lacks bank identity, network, supplier, recovery,
operational and regulatory controls. The repository explicitly documents these
gaps.

### Rebuild a complete production platform before acceptance

Rejected for the current scope because the goal is a demonstrable application
and evidence baseline. A real bank production implementation requires a formal
threat model and landing-zone design.

### Remove production aspirations from the repository

Rejected because the future target helps engineers and decision makers identify
which current choices are cost tactics versus durable architecture.

## Go-live gates

Production adoption requires the controls and deliverables in
[`production-readiness-roadmap.md`](../production-readiness-roadmap.md),
including approved outcomes, threat model, data classification, landing zone,
authorization review, backup and restore evidence, queue operations, service
ownership, secure delivery and residual-risk acceptance.

The prototype resource and spending trade-offs are recorded separately in
[ADR-0018](0018-prototype-cost-bundle-and-production-replacements.md).

