# ADR-0023: Internal service authentication and HTTP resilience

- **Status:** Accepted (resilience); Proposed (Entra application roles for internal calls)
- **Recorded:** 2026-12-20
- **Relevant areas:** Mortgage API, Products API, Eligibility API, web apps, security

## Context

The Mortgage API calls the Products and Eligibility APIs over internal
Container Apps ingress, and the customer and staff web apps call the Mortgage
API. Every HTTP hop needs timeouts that also cover the response body, bounded
retries that cannot duplicate a write, and a circuit breaker that reacts to a
slow or failing dependency without being tripped by cancelled browser
requests. The web apps must also avoid logging the customer's financial
values, which appear in the Products eligibility query string.

Entra ID tokens and managed identities protect every other hop (customer web,
staff web, Service Bus, SQL, Blob, Document Intelligence). The Products and
Eligibility APIs are reachable only inside the environment.

## Decision

### HTTP resilience

Use `Microsoft.Extensions.Http.Resilience` standard pipelines, configured in
[`IntegrationClientResilience`](../../PD.Mortgages.Infrastructure/Http/IntegrationClientResilience.cs)
and [`MortgageApiResilience`](../../PD.Mortgages.Client/MortgageApiResilience.cs):

- Products: 10-second request budget, 8-second attempt timeout, two retries
  with exponential back-off and jitter for transient outcomes (reads only).
- Eligibility: the same budget and attempt timeout; POSTs are never retried.
- Web apps to the Mortgage API: per-client budgets (30 s; 90 s for health;
  150 s for document analysis), attempt timeout at 80% of the budget, retries
  for safe methods only; pipeline failures surface as `HttpRequestException`
  with status 503 so the apps' temporary-unavailable handling applies.
- Circuit breakers count service timeouts and transient failures but not
  cancellation by the caller. Products and Eligibility open for 30 seconds
  once at least half of three or more sampled calls fail.
- A buffering handler reads the upstream body inside the pipeline so the
  timeouts cover the response body, and caps the body at 64 KiB.
- The default `HttpClient` request loggers are not registered for these
  clients because they log full URLs.

### Internal API authentication

The Mortgage API authenticates to the Products and Eligibility APIs with
shared service keys (`X-Product-Service-Key`, `X-Eligibility-Service-Key`).
Keys are generated per Aspire run locally and injected from deployment
configuration in Azure; the APIs expose internal ingress only.

**Proposed:** replace the keys with Entra application roles so that every hop
uses the same identity model:

1. Register application IDs for Products and Eligibility with one application
   role each (`Catalog.Read`, `Eligibility.Assess`).
2. Assign those roles to the Mortgage API's user-assigned managed identity in
   Bicep alongside its SQL and Blob role assignments.
3. In the Mortgage API, acquire tokens with the registered `TokenCredential`
   through a delegating handler on each typed client; locally, Aspire supplies
   the development credential.
4. In the Products and Eligibility APIs, require the role with
   `AddMicrosoftIdentityWebApi` and remove the key middleware in the same
   release.
5. Remove the key settings from `appsettings`, Bicep parameters, AppHost and
   the deployment scripts, and update ADR-0010 and ADR-0011.

The change must be validated in the live prototype before merge: the identity
and role-assignment wiring, not the application code, carries the risk.
Accepting both keys and tokens at once is rejected because it widens the
accepted-credential set without removing operational burden.

## Consequences

### Positive

- One resilience model across all HTTP hops, with no bespoke breaker code.
- Timeouts cover response bodies and are counted by the breakers.
- Customer financial values do not appear in HTTP client logs.
- Web requests retry only safe methods, so a retried POST cannot duplicate
  a draft or submission.

### Negative

- Shared keys have no rotation or audit story beyond redeploying
  configuration until the Entra change ships; rotation requires a maintenance
  window because overlapping keys are not accepted.
- Omitting the default client loggers loses per-request client timing logs;
  OpenTelemetry client spans and the server-side request log remain.

## Alternatives considered

- **Hand-written retry and circuit-breaker handlers per client:** rejected;
  they duplicate framework behaviour and are easy to misconfigure (for example
  an attempt timeout equal to the total budget, which the breaker never sees).
- **No resilience on the web-to-API hop:** rejected; a slow API would hold
  browser requests for the full client timeout with no short-circuit.
- **Accept keys and tokens together as a transition:** rejected as above.
