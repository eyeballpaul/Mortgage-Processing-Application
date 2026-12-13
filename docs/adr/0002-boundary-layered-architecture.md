# ADR-0002: Enforce Explicit Application Boundaries

- **Status:** Documented prototype choice
- **Recorded:** 2026-12-13
- **Relevant areas:** Mortgage platform and application engineering

## Context

The Mortgage area includes HTTP contracts, transport mapping, application
services, domain behavior, EF Core persistence and two web user interfaces.
Allowing web projects or clients to reference the domain and infrastructure
would leak persistence and business implementation details and would make API
changes harder to control.

## Decision

Separate the Mortgage implementation into explicit projects:

- `PD.Mortgages.Contracts`: wire request and response shapes and enums.
- `PD.Mortgages.Transport`: mapping between wire contracts and application models.
- `PD.Mortgages.Abstractions`: application interfaces and service boundaries.
- `PD.Mortgages.Application`: application orchestration and use cases.
- `PD.Mortgages.Domain`: business entities and rules.
- `PD.Mortgages.Domain.Types`: small shared value types and display enums.
- `PD.Mortgages.Infrastructure`: EF Core persistence, document providers and integrations.
- `PD.Mortgages.Api`: HTTP composition and authorization.
- `PD.Mortgages.Client`: typed client used by web applications.

The web applications and typed client must not reference the application,
domain or infrastructure implementation projects. `PD.Mortgages.Domain.Types`
is deliberately small and contains no entities or persistence behavior.

The architecture boundary test in `PD.Mortgages.Tests` asserts that web and
client assemblies do not directly reference implementation assemblies.

## Rationale

This structure gives a stable direction of dependencies: HTTP and UI concerns
use transport and abstraction types, while application and infrastructure
projects implement those boundaries. It makes it harder for web code to reach
through to EF Core or domain internals accidentally.

It also separates wire contracts from domain objects. Contract changes can be
versioned and coordinated with clients without exposing every entity property
or database field. The boundary is useful for a prototype, while remaining
practical enough for a later production migration.

## Consequences

### Positive

- Web projects depend on a typed client rather than infrastructure or domain types.
- Contract mapping is centralized and testable.
- Mortgage business logic can be tested independently of transport.
- Architecture boundary tests catch dependency regressions.

### Negative

- The project structure adds more mapping code and project references.
- A feature may need coordinated changes to contract, transport,
  abstraction, application and API projects.
- The repository structure is more complex than a single API project.

## Alternatives considered

### One application project

A single project would be simpler initially but would allow transport, domain
and persistence concerns to become coupled.

### Shared domain objects in HTTP contracts

Returning or accepting domain entities would expose entity lifecycle,
serialization and persistence details to external callers and would make
compatibility management harder.

### Full Clean Architecture or Ports and Adapters

The adopted boundaries are intentionally smaller than a highly prescriptive
port-and-adapter framework. They provide the required dependency direction
without introducing generated abstractions or an unnecessary framework.

## Implementation notes

The boundary is enforced in
[`ArchitectureBoundaryTests.cs`](../../PD.Mortgages.Tests/ArchitectureBoundaryTests.cs).
Implementation details are also described in [`architecture.md`](../architecture.md).

