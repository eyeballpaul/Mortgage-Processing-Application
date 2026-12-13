# Prototype security boundaries

This demonstration is not a production security boundary and must not process
real customer data. Report vulnerabilities through the
[security policy](../SECURITY.md), not a public issue.

## Implemented prototype boundaries

- Customer and staff web apps have public HTTPS ingress; APIs have internal
  app-level ingress in the same Container Apps environment. This is not
  workload or subnet isolation between apps.
- Customers are anonymous and drafts are associated with a server-side session
  actor. Staff sign in through Entra and require the configured staff role;
  Mortgage API validates caller and delegated identity claims.
- SQL and Blob use private endpoints and managed identities. Service Bus
  Basic and the registry remain public endpoints with identity-based access.
  Products and Eligibility additionally use separate service keys.
- Development customer authentication is restricted to Development. Request
  validation, security headers and in-process rate limits are prototype
  safeguards, not a distributed WAF or complete abuse controls.
- Secrets must not be committed, logged or put in URLs. Use the configured
  GitHub secrets and Key Vault paths described in the
  [setup guide](azure-on-demand-setup.md).

See [identity and secrets](components/infrastructure/identity-and-secrets.md),
[architecture](architecture.md), and [API authentication](API_DOCUMENTATION.md#authentication)
for the detailed boundaries and rotation limitations.

## Production work

Perform an independent threat model and security, privacy, compliance and
operational reviews. Define customer identity, staff conditional access and
managed-device policy, private origins and controlled egress, distributed
abuse protection, secret rotation, audit integrity, central security
monitoring, retention and deletion, recovery, supplier controls and incident
response. Verify each control in the actual deployed environment. The
[productionisation roadmap](production-readiness-roadmap.md) is a starting
checklist, not a certification.
