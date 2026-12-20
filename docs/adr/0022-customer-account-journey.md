# ADR-0022: Customer accounts and application ownership

- **Status:** Prototype implementation; partial live tenant validation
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

The subsequent [ADR-0023](0023-submitted-application-corrections.md) records
the staff correction workflow and customer visibility after submission.

## Consequences

Session loss can lose an unlinked anonymous draft. Account linking uses
optimistic concurrency and records an audit event. Account isolation and
staff visibility are enforced by the API, not just the UI. A tenant, user
flow and application registration must be configured separately; without
them the account and submission journey is unavailable.

Registration, sign-in and manual linking of one draft were exercised against
a live external tenant on 19 December 2026. On 20 December, a fictional
journey on the Azure custom domain exercised customer sign-in and automatic
draft linking, submission, PNG upload and customer/staff download, staff
document verification, and staff correction and financial review with customer
visibility. A later check on 20 December signed the first customer out and
used a second customer account: the first account's application was absent
from its list, opening it returned 404, and requesting its document while a
separate draft was active returned 404. This is a limited live isolation
check, not exhaustive authorization testing. A disposable SQL browser test
also verified recovery from a simulated lost submission response and a single
submission, audit event and outbox entry. That failure was not injected into
Azure. Other file types and real email delivery remain unvalidated live.
This prototype is not approved for real customer data: MFA and recovery,
privacy and retention controls, abuse prevention and malware scanning need
separate production design and validation.
