# ADR-0023: Correcting submitted applications

- **Status:** Documented prototype choice
- **Relevant areas:** Staff and customer journeys, audit, financial review

## Context

Staff need to correct details entered incorrectly after submission without
replacing the submission evidence or treating a new change as another
submission. Financial changes can make the original indicative decision or
selected product inappropriate.

## Decision

Allow authorized staff to correct applicant, property and financial details
on submitted or awaiting-information applications. Require a reason and
retain the before and after values, staff identity and timestamp in the
staff-only correction history. Use application versions to reject stale
writes. Consent and the product selected at submission are not editable
through this workflow.

Retain the original submission decision, product terms, receipt timestamp
and outbox event. Changes to property, deposit, income, commitments or
employment require staff to run a fresh indicative assessment and product
eligibility check, inspect the result and confirm it separately. A later
financial change invalidates that review. Keep previous reviews as history.
An unavailable or changed product, a decision outside the indicative range,
or a decision without a credit check requires follow-up. Confirmation records
review; it is not a lending approval.

Show customers that a correction was made and display their current details
and review or follow-up status. Do not expose the correction reason or prior
values through the customer response. Changing the application email does not
change the account identity, which continues to use the validated tenant and
object IDs described in [ADR-0022](0022-customer-account-journey.md).

## Consequences

Corrections do not create a second submission notification. There is no
automatic customer correction notification or separate action for resolving
a follow-up flag. Staff must manage follow-up outside this prototype.
Financial reassessment depends on the Eligibility and Products services; a
failed call does not constitute a decision or complete the review.

Correction history contains personal and financial data. It requires the
same protection and retention planning as the application itself; ordinary
audit entries record changed field names, not values or reasons. A production
implementation needs an approved correction, notification, retention and
review policy. Local simulated browser and SQL tests are not live Entra,
Azure or real-lender validation.

On 20 December 2026, a fictional Azure journey exercised a combined contact
and financial correction, staff reassessment and confirmation, correction
history, and customer-visible current details and review status. The
original decision and product terms remained visible; the audit history
showed one submission event. This does not validate real-lender behavior,
failure recovery or every correction scenario. A separate limited live
cross-account check is described in [ADR-0022](0022-customer-account-journey.md).
