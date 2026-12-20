# ADR-0005: Use MVC Web Applications with an Internal Mortgage API

- **Status:** Accepted
- **Recorded:** 2026-12-20
- **Relevant areas:** Customer experience and application engineering

## Context

The prototype provides customer and staff journeys while requiring server-side
authorization, session ownership and controlled access to application data.
The user interfaces need to share mortgage behavior without trusting browser
supplied identity or role headers.

## Decision

Implement customer and staff interfaces as separate ASP.NET Core MVC
applications (`PD.Mortgages.Customer.Web` and `PD.Mortgages.Staff.Web`). Both
call the internal Mortgage API through typed HTTP clients. The customer web
app owns a distributed session for server-generated actor identity and
submission recovery. The staff web app uses delegated Entra identity but has
no independent SQL database.

The APIs use internal app-level ingress in Azure. Browser clients are not given
a public route to the Mortgage, Products or Eligibility APIs.

## Rationale

Server-rendered MVC keeps authentication and API key or service identity
operations away from browser JavaScript. It allows the web applications to
share a typed transport and to enforce anti-forgery and session ownership
server-side.

The internal API is the single owner of mortgage application behavior. It
validates both customer session actors and delegated staff identities instead
of accepting identity fields from the browser or staff web request.

## Consequences

### Positive

- Browser code does not hold Mortgage API credentials or direct database access.
- The API centralizes authorization and audit attribution.
- MVC is practical for the fictional demonstration workflows.
- Web applications can have separate ingress and service identities.

### Negative

- Server-side HTTP calls add latency and failure modes.
- Customer and staff web apps have to manage their own cookie, session and
  authentication behavior.
- MVC is less suitable than a separate SPA or native client for highly
  interactive journeys, but that trade-off is out of scope for this prototype.

## Alternatives considered

### Public direct browser-to-API calls

This would expose supporting API endpoints and require browser credentials or
tokens to be managed in JavaScript. Rejected as less suitable for the
prototype; it weakens server-side session ownership.

### One combined web and API application

A combined application would simplify local hosting but would blur presentation
and service boundaries and make independent API authorization harder to test.

### SPA with BFF

This is a viable future pattern but adds significantly more browser, token and
API development complexity for the current workflows.
