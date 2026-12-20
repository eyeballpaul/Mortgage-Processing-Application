# ADR-0021: Customer accounts and application ownership

- **Status:** Accepted
- **Recorded:** 2026-12-20
- **Relevant areas:** Customer journey, identity, privacy

## Decision

Allow anonymous assessment, illustrative DIP and product selection. Require
sign-in with a separate Microsoft Entra External ID customer tenant before
review and explicit submission. When the customer chooses sign-in to save, an
antiforgery-protected request automatically links the browser's draft to the
signed-in account; without JavaScript, the customer can continue manually.
Saving does not submit the application.
Use validated tenant and object IDs, not email, as the durable owner identity.
The trusted customer web workload asserts that identity to the internal API.

Allow the account owner to reopen a submitted application and upload documents.
Show missing identity, income and address evidence without blocking submission
or staff review. Hide customer-started drafts from staff, while preserving
access to staff-created drafts.

The subsequent [ADR-0022](0022-submitted-application-corrections.md) records
the staff correction workflow and customer visibility after submission.

## Consequences

Session loss can lose an unlinked anonymous draft. Account linking uses
optimistic concurrency and records an audit event. Account isolation and
staff visibility are enforced by the API, not just the UI. A tenant, user
flow and application registration must be configured separately; without
them the account and submission journey is unavailable.

Account isolation is enforced by the API: an account's applications are listed
only to that account, and other accounts receive 404 for its applications and
documents. The disposable SQL browser tests cover automatic draft linking,
submission, document upload and download, recovery from a lost submission
response, and the single submission, audit event and outbox entry that result.
These are not live Entra or Azure validation; a configured external tenant is
required for live checks, and real email delivery is not exercised.
This prototype is not approved for real customer data: MFA and recovery,
privacy and retention controls, abuse prevention and malware scanning need
separate production design and validation.
