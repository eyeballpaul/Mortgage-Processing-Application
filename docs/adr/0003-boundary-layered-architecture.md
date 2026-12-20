# ADR-0003: Enforce Explicit Application Boundaries

- **Status:** Accepted
- **Recorded:** 2026-12-20
- **Relevant areas:** Mortgage platform and application engineering

## Context

The Mortgage area includes HTTP contracts, transport mapping, application
services, domain behavior, EF Core persistence and two web user interfaces.
Allowing web projects or clients to reference the domain and infrastructure
would leak persistence and business implementation details and would make API
changes harder to control. Cross-cutting hosting concerns (logging, telemetry,
security headers, rate limiting) and the notification message contract are
needed by several deployables and must not be duplicated or shared as loose
source files.

## Decision

Separate the Mortgage implementation into explicit projects, one assembly per
project, with namespaces that match assembly names:

- `PD.Mortgages.Contracts`: wire request and response shapes and enums.
- `PD.Mortgages.Transport`: mapping between wire contracts and application models.
- `PD.Mortgages.Abstractions`: application interfaces and service boundaries.
- `PD.Mortgages.Application`: application orchestration and use cases.
- `PD.Mortgages.Domain`: business entities, rules and domain events.
- `PD.Mortgages.Domain.Types`: small shared value types, display enums and
  `MortgageConcurrencyException`.
- `PD.Mortgages.Infrastructure`: EF Core persistence and migrations, document
  storage providers, HTTP integrations and document analysis.
- `PD.Mortgages.Api`: HTTP composition and authorization.
- `PD.Mortgages.Client`: typed client used by web applications.

Shared concerns live in their own referenced projects:

- `PD.ServiceDefaults`: Serilog, OpenTelemetry, correlation, security headers,
  CORS, rate limiting, exception handling and the JSON health writer.
- `PD.Mortgages.Events`: the `SubmissionMessage` contract and the
  `NotificationServiceBus` client factory shared by the publisher and worker.
- `PD.Notifications.Persistence`: the notifications `DbContext` and migrations.

Build settings are centralised in `Directory.Build.props` (`net11.0`, nullable,
implicit usings, warnings as errors) and `Directory.Packages.props` (central
package versions). Every project except the Playwright browser tests belongs
to `PD.Mortgages.slnx`, and `tests/check-solution-membership.sh` enforces
this in CI.

The web applications, typed client, abstractions and transport projects must
not reference the application, domain or infrastructure implementation
projects. `PD.Mortgages.Domain.Types` is deliberately small and contains no
entities or persistence behavior.

The architecture boundary test in `PD.Mortgages.Tests` asserts that the web,
client, abstractions and transport assemblies do not reference
`PD.Mortgages.Application`, `PD.Mortgages.Domain` or
`PD.Mortgages.Infrastructure`.

## Rationale

This structure gives a stable direction of dependencies: HTTP and UI concerns
use transport and abstraction types, while application and infrastructure
projects implement those boundaries. It makes it harder for web code to reach
through to EF Core or domain internals accidentally.

It also separates wire contracts from domain objects. Contract changes can be
versioned and coordinated with clients without exposing every entity property
or database field. Putting shared hosting code and message contracts in
referenced projects means each deployable compiles one copy and tooling
(central package versions, analyzers) applies uniformly. The boundary is
useful for a prototype, while remaining practical enough for a later
production migration.

## Consequences

### Positive

- Web projects depend on a typed client rather than infrastructure or domain types.
- Contract mapping is centralized and testable.
- Mortgage business logic can be tested independently of transport.
- Architecture boundary tests catch dependency regressions.
- Hosting defaults and the notification contract have one owner each.

### Negative

- The project structure adds more mapping code and project references.
- A feature may need coordinated changes to contract, transport,
  abstraction, application and API projects.
- The repository structure (29 project files) is more complex than a single
  API project.

## Alternatives considered

### One application project

A single project would be simpler initially but would allow transport, domain
and persistence concerns to become coupled.

### Shared domain objects in HTTP contracts

Returning or accepting domain entities would expose entity lifecycle,
serialization and persistence details to external callers and would make
compatibility management harder.

### Linked source files for shared code

Compiling the same source into several assemblies avoids a project reference
but produces duplicate types, inconsistent namespaces and no single place to
test the shared behavior.

### Full Clean Architecture or Ports and Adapters

The adopted boundaries are intentionally smaller than a highly prescriptive
port-and-adapter framework. They provide the required dependency direction
without introducing generated abstractions or an unnecessary framework.

## Implementation notes

The boundary is enforced in
[`ArchitectureBoundaryTests.cs`](../../PD.Mortgages.Tests/ArchitectureBoundaryTests.cs).
Implementation details are also described in [`architecture.md`](../architecture.md).
