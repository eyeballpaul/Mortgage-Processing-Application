# ADR-0001: Use .NET, ASP.NET Core and .NET Aspire

- **Status:** Documented prototype choice
- **Recorded:** 2026-12-13
- **Relevant areas:** Application and platform engineering

## Context

The system contains MVC web applications, HTTP APIs, an outbox publisher,
background notification processing, EF Core persistence, Azure deployment
automation and automated tests. It needs one coherent local development
experience, a conventional enterprise .NET implementation and deployable
containers for Azure.

The team also needs to demonstrate both request processing and service
interaction in a lightweight local environment. A separate orchestration
technology would add setup and operational cost without being necessary for
the prototype's goals.

## Decision

Use the following platform:

- The repository-pinned .NET SDK for application code.
- ASP.NET Core MVC for the customer and staff web applications.
- ASP.NET Core APIs for Mortgage, Products and Eligibility services.
- EF Core for SQL-backed persistence and migrations.
- .NET Aspire for local orchestration, service discovery and dashboard access.
- Docker or container images for local and Azure runtime packaging.

The repository is organized as an `.slnx` solution. Each deployable or domain
project has a separate project file and remains independently buildable.

## Rationale

The platform provides first-party support across HTTP, MVC, EF Core, hosting,
dependency injection, configuration, health checks, authentication and testing.
This removes the need for a broad framework stack and gives local and Azure
hosting the same application abstractions.

Aspire provides a low-cost development topology: it starts the web apps and
APIs, local SQL resources and the Service Bus emulator while keeping their
relationships visible in one dashboard. It does not replace Azure design or
Azure-specific resilience testing.

## Consequences

### Positive

- Shared conventions and a small set of frameworks across applications.
- Local services start with reproducible configuration and service discovery.
- Container packaging is compatible with Azure Container Apps.
- The implementation benefits from ASP.NET Core, EF Core and .NET tooling.

### Negative

- Developers must install the pinned .NET SDK and container prerequisites.
- Aspire behavior is not a substitute for validating Azure networking,
  managed identity and scaling.
- The local emulator and local SQL resources do not prove production
  availability or durability.

## Alternatives considered

### ASP.NET Core only

Using manual process startup would remove Aspire dependencies, but would make
multi-service local setup slower and make service discovery and observability
more error-prone.

### Kubernetes

Kubernetes would provide stronger orchestration and portability but would be
disproportionate for this prototype and would add cluster, security and
operational cost.

### A different application platform

Node.js or Java could implement the same behavior, but would create less
consistency with the repository's existing C#, EF Core and Azure deployment
investments.

## Implementation notes

- [`PD.Mortgages.slnx`](../../PD.Mortgages.slnx) is the solution entry point.
- [`PD.AppHost`](../../PD.AppHost/) coordinates the local runtime.
- The local SQL container and Service Bus emulator are documented in
  [`architecture.md`](../architecture.md).

