# ADR-0002: Separate Mortgage, Product, Eligibility and Notification Responsibilities

- **Status:** Documented prototype choice
- **Recorded:** 2026-12-13
- **Relevant areas:** Domain and platform engineering

## Context

The prototype contains four different business concerns:

1. Mortgage application ownership, audit, documents and submission.
2. Product catalog and terms.
3. Stateless indicative eligibility decisions.
4. Asynchronous notification processing.

A single process could have served all of these initially, but the repository
needs to demonstrate independent deployment, authorization and scaling
boundaries.

## Decision

Deploy these responsibilities in separate services or applications:

- the Mortgage API owns mortgage applications, audit history, documents and
  submission state;
- the Products API owns product data and catalog versions;
- the Eligibility API owns stateless demonstration eligibility rules;
- the Outbox Publisher reads mortgage outbox records and wakes or publishes;
- the Notifications Worker consumes notification messages and records or sends
  notification results.

The customer and staff web applications are separate deployable presentation
applications. They call the Mortgage API rather than reading mortgage data
directly.

## Rationale

Separating the services demonstrates independent ownership and allows the
notification and eligibility paths to evolve without making the web apps own
domain implementation details.

The Mortgage API remains the aggregate owner for a mortgage submission. It
invokes Products and Eligibility as supporting services and validates versions
before committing a result or submission.

Eligibility is deliberately stateless. It receives only the minimum sample
inputs and a distinct service key, while Mortgage stores the saved decision,
rule version and audit evidence.

## Consequences

### Positive

- Independent deployables and least-privilege identities.
- Clear ownership of application state and notification side effects.
- Stateless eligibility logic can scale independently.
- The Products catalog can evolve separately from mortgage application data.

### Negative

- Distributed calls require timeouts, cancellation and failure handling.
- The prototype has more deployment units and operational relationships.
- A single user journey spans several processes and databases.
- Network calls and queue delivery introduce partial-failure cases.

## Alternatives considered

### One monolithic application

A monolith would reduce infrastructure cost and distribution complexity, but
it would not demonstrate the separate identity and deployment boundaries used
to discuss the production target.

### One shared database

This would remove SQL separation but would weaken ownership and make migrations
and role assignment harder to isolate.

### Direct customer and staff access to all services

This is unnecessary. Browser-facing applications call the Mortgage API through
server-side HTTP, keeping supporting APIs internal and reducing the attack
surface.

## Scope limitations

The service separation is not a claim that these deployables are independently
scalable or resilient in Azure today. Their live scale behavior and production
capacity need separate validation.

