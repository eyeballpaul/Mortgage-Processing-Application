# ADR-0024: Internal service authentication and HTTP resilience

- **Status:** Documented prototype choice; Entra migration proposed, not implemented
- **Recorded:** 2026-12-20
- **Relevant areas:** Mortgage API, Products API, Eligibility API, web apps, security

## Context

The Mortgage API calls the Products and Eligibility APIs with static shared
keys (`X-Product-Service-Key`, `X-Eligibility-Service-Key`) checked by custom
middleware, while every other hop (customer web, staff web, Service Bus, SQL,
Blob, Document Intelligence) uses Microsoft Entra ID tokens or managed
identities. The keys have no rotation or audit story beyond redeploying
configuration. Until this record, each client also carried a hand-written
retry, timeout and circuit-breaker `DelegatingHandler`, and the web apps'
calls to the Mortgage API had no resilience beyond a 30-second timeout.

## Decision

### Now: standard resilience, keys retained

1. Replace the hand-written handlers with `Microsoft.Extensions.Http.Resilience`
   standard pipelines, configured in
   [`IntegrationClientResilience`](../../PD.Mortgages.Infrastructure/Http/IntegrationClientResilience.cs)
   and [`MortgageApiResilience`](../../PD.Mortgages.Client/MortgageApiResilience.cs):
   - Products: 10-second request budget, 8-second attempt timeout, two retries
     with exponential back-off and jitter for transient outcomes.
   - Eligibility: the same budget and attempt timeout; POSTs are never retried.
   - Web apps to the Mortgage API: per-client budgets (30 s, 90 s health,
     150 s document analysis), attempt timeout at 80% of the budget, retries
     for safe methods only; pipeline failures surface as
     `HttpRequestException` with status 503 so existing handling applies.
   - Circuit breakers count service timeouts and transient failures but not
     cancellation by the caller. Products and Eligibility open for 30 seconds
     once at least half of three or more sampled calls fail.
   - A buffering handler reads the upstream body inside the pipeline so the
     timeouts also cover the response body, and caps the body at 64 KiB.
   - The default `HttpClient` request loggers are removed for these clients
     because they log full URLs; the Products eligibility URL carries the
     customer's property value and deposit.
2. Keep the shared keys for the prototype. They are generated per Aspire run
   locally and injected from deployment configuration in Azure, and the APIs
   use internal ingress only.

### Next: Entra application roles for internal calls

Replace the keys with Entra ID tokens in one coherent, live-validated change:

1. Register `api://pd-products` and `api://pd-eligibility` application IDs
   with one application role each (`Catalog.Read`, `Eligibility.Assess`).
2. Assign those roles to the Mortgage API's user-assigned managed identity in
   Bicep alongside its existing SQL and Blob role assignments.
3. In the Mortgage API, acquire tokens with the already-registered
   `TokenCredential` (`DefaultAzureCredential`) through a delegating handler
   on each typed client; locally, Aspire supplies the development credential.
4. In the Products and Eligibility APIs, add `AddMicrosoftIdentityWebApi`
   with the existing `TracingRegistration`/`ServiceDefaults` wiring, require
   the role, and remove `ProductApiKeyMiddleware` and the Eligibility key
   filter in the same release.
5. Remove the key settings from `appsettings`, Bicep parameters, AppHost and
   the deployment scripts, and update ADR-0010 and ADR-0011.

The change must be validated in the live prototype before merge because the
identity and role-assignment wiring, not the application code, is where the
risk lies. A half-way step that accepts both keys and tokens was rejected: it
widens the accepted-credential set without removing operational burden.

## Consequences

### Positive

- One resilience model across all HTTP hops, with no bespoke breaker code.
- Timeouts now cover response bodies and are counted by the breakers.
- Customer financial values no longer appear in HTTP client logs.
- Web requests retry only safe methods, so a retried POST cannot duplicate
  a draft or submission.

### Negative

- Shared keys remain until the Entra change ships.
- Circuit-breaker semantics changed from "three consecutive failures" to a
  sampled failure ratio; the observable behaviour (short-circuit after
  repeated failures, 30-second break) is unchanged but counts differ.
- Removing the default client loggers loses per-request client timing logs;
  OpenTelemetry client spans and the server-side request log remain.
