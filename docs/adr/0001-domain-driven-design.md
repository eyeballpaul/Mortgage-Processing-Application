# ADR-0001: Model Mortgage Rules Around the Domain

- **Status:** Accepted
- **Recorded:** 2026-12-20
- **Relevant areas:** Domain and application engineering

## Context

A mortgage journey contains business concepts and rules that outlive a
particular web page, database table or HTTP request. Applicant details,
property and deposit, consent, an indicative decision and selected product
terms all affect whether an application can be submitted. These concerns need
to remain understandable and testable as the prototype changes.

The repository also separates mortgage applications, products, indicative
eligibility and notifications. Their models and responsibilities differ even
when they participate in the same journey.

## Decision

Use a **domain-driven design-inspired** approach: express important business
concepts and state transitions in domain models, and organize the implementation
around distinct areas of responsibility. This describes the code as it is; it
does not claim full adoption of every DDD practice.

- Treat a mortgage application as the main aggregate for its journey. Its
  [`MortgageApplication`](../../PD.Mortgages.Domain/Entities/MortgageApplication.cs)
  entity exposes operations for changing details, recording consent and
  decisions, selecting products, adding documents and submitting. These methods
  enforce rules such as editability and matching saved product terms.
- Let the aggregate describe its own side effects. `Submit()` raises an
  `ApplicationSubmitted` domain event and the aggregate buffers the audit
  entries it records; the repository persists both with the snapshot (see
  the [outbox decision](0008-transactional-outbox.md)). Timestamps come from
  an injected `TimeProvider`, and a `Version` concurrency token guards
  concurrent writes.
- Model related facts explicitly. A
  [`SelectedMortgageProductSnapshot`](../../PD.Mortgages.Domain/Entities/SelectedMortgageProductSnapshot.cs)
  captures the selected terms and catalog version with the application.
  Products use a [`LoanToValue`](../../PD.Products.Domain/ValueObjects/LoanToValue.cs)
  value object to validate and calculate a ratio, and a
  [`ProductEligibilityService`](../../PD.Products.Domain/Services/ProductEligibilityService.cs)
  to apply product limits.
- Keep orchestration separate from entity behavior. The
  [`MortgageApplicationService`](../../PD.Mortgages.Application/Services/MortgageApplicationService.cs)
  coordinates repositories and calls to Products and Eligibility, checks
  versions, records audit information and invokes domain operations. The
  eligibility decision is rechecked against the application version after
  its external call.
- Keep ownership clear across the service boundaries: Mortgage owns application
  state, Products owns catalog data, Eligibility provides a stateless indicative
  decision, and notification components handle the resulting asynchronous
  work. The separate [service decision](0002-service-decomposition.md) and
  [persistence decision](0006-database-per-boundary.md) describe their scope.

## Rationale

Putting state transitions alongside the application model makes rules easier
to find and exercise without depending on the UI. Explicit product snapshots
preserve the terms selected for an application even if the catalog later
changes. Separating orchestration from those rules keeps external calls and
storage coordination from defining the domain model by themselves.

Distinct ownership reduces accidental coupling, but introduces distributed
failure and consistency concerns. This is a practical prototype trade-off,
not proof that the identified areas are formally validated bounded contexts.

## Consequences

### Positive

- Business rules and terminology are visible in code and can be tested
  independently of HTTP endpoints.
- Product and eligibility responsibilities can change without directly
  sharing the mortgage entity.
- Version checks and snapshots help protect a journey from stale external
  results and changing product terms.

### Negative

- Domain, application, contract and persistence models require mapping and
  coordinated changes.
- Cross-service operations require explicit failure handling and consistency
  checks; separate deployables do not create a single transaction.
- Rules are not all in one place: application services coordinate external
  checks and persistence, and rehydration restores saved state.
- The illustrative eligibility rules and validation ranges are not approved
  mortgage policy or a production lending decision.

## Alternatives considered

### Put business rules in controllers and persistence models

This would reduce the number of layers initially, but would couple rules to
transport or storage and make them harder to exercise independently.

### Apply a comprehensive DDD framework everywhere

Formal strategic modelling, richer value objects and stricter aggregate
boundaries may be appropriate as the product matures, but would add work that
the prototype does not demonstrate or require uniformly.

## Scope and evidence

The implementation uses DDD concepts selectively; service boundaries do not
by themselves establish validated bounded contexts, a formal ubiquitous
language, event sourcing or CQRS. Domain rules, boundary assumptions and
aggregate consistency would need review with business and risk experts before
production use.

See the [layering decision](0003-boundary-layered-architecture.md),
[architecture overview](../architecture.md), the
[mortgage domain tests](../../PD.Mortgages.Tests/MortgageApplicationTests.cs)
and [product value-object tests](../../PD.Products.Tests/LoanToValueTests.cs).
