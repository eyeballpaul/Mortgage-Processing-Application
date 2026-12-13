# ADR-0013: Apply Defense-in-Depth Controls to the Prototype

- **Status:** Accepted
- **Date:** 2026-12-13
- **Decision owners:** Security and application engineering

## Context

Mortgage workflows contain personal and financial information and require
staff-only actions, upload validation and abuse protection. The prototype
operates with fictional data but should demonstrate basic enterprise security
controls and state its limitations clearly.

## Decision

Implement the following baseline controls:

- HTTPS in production and secure, HTTP-only session cookies;
- HSTS and security headers;
- environment-specific CORS policy;
- rate limiting for customer start and dynamic web requests;
- request validation and model binding protections;
- authorization policies for customer and staff behavior;
- Azure managed identities and Entra authentication;
- private SQL and Blob access;
- separate workload identities and scoped application roles;
- secrets outside source and images;
- PII masking and correlation identifiers in logs;
- explicit rejection of browser-supplied staff identity headers.

Development-only authentication and permissive local configuration must remain
restricted to the Development environment.

## Rationale

No single control is a complete boundary. HTTPS and security headers protect
browser transport, CORS restricts browser origins, authorization restricts
data and actions, managed identity removes secrets from runtime configuration,
and private endpoints limit data-plane reachability.

Rate limiting is a basic replica-level abuse control, not a distributed WAF.
Request validation and audit attribution reduce invalid or unattributed actions.

## Consequences

### Positive

- Staff and customer actions have distinct authorization.
- Azure runtime access has fewer embedded credentials.
- SQL and document public network access is disabled.
- Tests can verify headers and authorization behavior.
- Logs avoid storing API keys and have guidance for PII masking.

### Negative

- CORS and security headers require environment-specific configuration.
- In-process limits do not protect a multi-replica or proxy deployment reliably.
- Public staff and customer ingress remains in the prototype.
- Security hardening does not equal a production threat model or penetration test.

## Alternatives considered

### Trust the reverse proxy or platform only

Rejected because application authorization and validation are still needed
for object ownership and staff actions.

### Store all credentials in Key Vault

Key Vault remains appropriate for unavoidable credentials, but managed identity
is preferable for Azure service access and avoids secret round trips.

### Apply per-request third-party authorization middleware

No third-party framework is needed for the current ASP.NET Core policies and
Entra claims; application-level policy checks keep behavior close to the API.

## Production gaps

The production roadmap requires an approved WAF, DDoS and abuse controls,
private edge origins, managed-device workforce access, robust support identity,
malware scanning, distributed rate limiting and centralized SIEM monitoring.

