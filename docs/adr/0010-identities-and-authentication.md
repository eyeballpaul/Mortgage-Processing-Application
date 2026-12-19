# ADR-0010: Use Entra ID and Managed Identities with Scoped Authorization

- **Status:** Amended by ADR-0022 for customer identity
- **Recorded:** 2026-12-13
- **Relevant areas:** Identity, security and platform engineering

## Context

The application has three identity categories:

- customers who can begin with a server-side session and link an account;
- staff users who sign in through Microsoft Entra ID;
- applications and jobs that access APIs, SQL, Blob, Service Bus and Key Vault.

The prototype needs a clear separation between user identity and workload
identity and must avoid secrets embedded in source or images.

## Decision

Use Microsoft Entra ID for staff and workload authentication:

- customer applications use a server-generated session actor or a linked
  customer account, asserted by a managed identity carrying the
  `MortgageCustomer` application role;
- staff use delegated Entra sign-in and must have the delegated
  `Mortgage.Staff` scope and `MortgageStaff` API role;
- the Mortgage API validates issuer, audience, caller client ID, tenant, user
  object ID and staff role;
- service-to-service APIs use distinct application secrets or keys for the
  local prototype and managed identities where supported;
- Azure workload identities are separate for the web app, APIs, publisher,
  worker and bootstrap job.

SQL and Blob access use Azure managed identities and private endpoints.
Service Bus uses managed identity send and receive roles. The Notification
Worker optionally references a secret from Key Vault.

## Rationale

Delegated staff identity provides attributable sign-in and role checks.
Customer actors are derived server-side rather than supplied directly by the
browser, and the customer web app authenticates to the API with its managed identity. These separate
models ensure that the staff web app cannot simply assign itself a staff role
and that browsers do not receive API credentials.

Separate identities permit resource-level and queue-level least privilege.
Runtime identities are not migration identities, preventing a web or API
runtime identity from gaining database schema administration rights.

## Consequences

### Positive

- No application passwords are needed for most Azure runtime access.
- Staff authorization can be audited against Entra claims.
- Each workload can receive only the data or queue role it needs.
- Secret rotation and identity review can be automated or scheduled.

### Negative

- Entra app registration and callback setup add deployment steps.
- Managed identity propagation and SQL permissions require a bootstrap phase.
- Development uses a credential or custom header and must never be enabled in
  production.
- The staff in-memory token cache is not shared across replicas.

## Alternatives considered

### Browser-supplied role or identity headers

Rejected because callers could forge identity and cannot be treated as an
authorization boundary.

### Shared managed identity

Rejected because it would grant unrelated applications broader SQL, Blob or
queue access than required.

### Shared API key for every service

The prototype does not use a single key for every service. Products and
Eligibility each use a distinct shared key in Azure as well as local
configurations, and require coordinated rotation. Azure managed identity is
used for supported data-plane access.

## Production requirements

The prototype does not provide phishing-resistant MFA, managed-device policy,
Conditional Access or a production break-glass process. These are required
before bank use and are described in the production roadmap.

## Customer accounts

Customer identity and draft ownership are amended by
[ADR-0022](0022-customer-account-journey.md). Staff and workload identity
decisions above remain in place.

