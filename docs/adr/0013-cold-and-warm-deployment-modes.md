# ADR-0013: Support Cold and Warm Deployment Modes

- **Status:** Documented prototype choice
- **Recorded:** 2026-12-13
- **Relevant areas:** Platform and finance engineering

## Context

The prototype is used intermittently for demonstrations and development. Keeping
all Container Apps and SQL capacity continuously active adds significant cost.
The project also supports demo scenarios where a warm, immediately responsive
environment is preferable.

## Decision

Expose a deployment mode with two values:

- `cold` sets web and API minimum replica counts to zero and minimizes always-on
  platform cost.
- `warm` sets web and API minimum replica counts to at least one and enables
  readiness and liveness probes.

SQL free allowance and app scaling remain prototype cost mechanisms. The
two explicit creation actions select the mode. It is saved in an Azure
resource-group tag so later reconciliation preserves it. See [deployment
modes](../deployment-modes.md) for the operator procedure and recovery.

## Rationale

The mode provides an explicit cost and responsiveness trade-off. Cold mode
suits unattended development and prototypes. Warm mode suits stakeholder demos
and testing where cold-start delay is unacceptable.

Warm mode also allows the platform to remove or add replicas based on health
and load. Mortgage API readiness queries its repository, including SQL when
SQL-backed; liveness remains process-only. Other web/API readiness checks do
not prove dependency health.

## Consequences

### Positive

- Users can choose a lower-cost or lower-latency mode.
- Infrastructure configuration is centralized in Bicep parameters.
- Warm replicas reduce app cold starts, but do not guarantee warm SQL or latency.
- Prototype data and databases remain across redeployment.

### Negative

- Cold starts can take seconds and SQL can introduce longer resume delays.
- Warm mode creates continuous compute cost.
- Zero minimum replicas do not guarantee that SQL or connections remain paused.
- Replicas and health probes do not provide production availability guarantees.

## Alternatives considered

### Warm only

Rejected for an occasionally used prototype because of continuous Azure cost.

### Cold only

Rejected because stakeholder demos need predictable response behavior and
because health probe validation was a documented requirement.

### Automatic usage forecasting

Rejected as too complex and uncertain for a prototype. Deployment mode remains
an operator choice.

## Invariants

- The default mode must remain cost-conscious.
- Mode changes must not delete application data or migration histories.
- A warm deployment must have a budget and cost alerting plan.
- Azure budgets are alerts, not spending limits.

