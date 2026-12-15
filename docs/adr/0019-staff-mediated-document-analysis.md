# ADR-0019: Use Staff-Mediated Document Analysis Suggestions

- **Status:** Documented prototype choice
- **Recorded:** 2026-12-14
- **Relevant areas:** Mortgage operations, application engineering, Azure platform and data protection

## Context

Mortgage applications require several document types, and staff need a quick
way to see what has been uploaded, what is missing and which values may be
relevant. Manual review remains necessary: a document's class and extracted
values can be wrong, and classification does not establish authenticity.

The prototype uses fictional data and should demonstrate the workflow without
silently introducing real-data processing, large infrastructure costs or
claims of model accuracy. The architecture must keep customer documents in
their existing private storage and keep training material separate.

## Decision

Use an explicitly staff-triggered, human-reviewed analysis flow:

- Staff Web requests analysis for one uploaded document through the
  staff-authorized Mortgage API.
- The Mortgage API sends the document to Azure Document Intelligence using
  Entra managed identity authentication. Local/key authentication is disabled
  on the F0 resource.
- A custom classifier proposes one of proof-of-address, proof-of-income or
  proof-of-identity. For a recognized class above the prototype threshold, the
  API requests Layout key/value extraction and maps only a small allowlist of
  labels.
- Store the proposed type and values, classifier ID, score and timestamp in
  the existing document review snapshot. Do not treat the analysis as
  verification. Staff must inspect, correct and explicitly verify it.
- Running analysis replaces the current review and clears verification.
  Require the expected application version to avoid stale updates; audit the
  action without writing extracted values to the audit record.
- Train and evaluate the prototype classifier only with generated fictional
  PDFs in a separate Blob account. Keep customer documents in the existing
  private document store. Grant the Document Intelligence system identity
  reader access to the training container and do not use account keys.
- Provision the F0 resource and training storage with Bicep. Run idempotent
  classifier setup from cold/warm creation and deploy-changes workflows, with
  a durable pending marker to prevent blind retries after uncertain training
  operations. Retain the F0 resource during guarded prototype cleanup but
  delete the separate training storage.

The prototype originally used a 0.85 score threshold. A live evaluation
classified all six generated holdouts correctly but scored them between 0.764
and 0.825. The threshold was lowered to 0.70, and subsequently to 0.65 after a
seeded address document scored 68%, at the owner's request. Choosing thresholds
after seeing those scores is not an independent accuracy test. Neither the
threshold nor the holdouts are calibrated
evidence of accuracy. A closed-set classifier
may assign an unrelated document a high score. Analysis is bounded to the F0
file/page limits in code; unsupported, encrypted or oversized documents fail
explicitly rather than being silently truncated.

## Rationale

Staff initiation preserves an explicit human decision point and avoids
unrequested background processing. Reusing the Mortgage API preserves the
existing ownership boundary for documents, review state, authorization,
concurrency and audit. Managed identity avoids service keys and separates
customer document storage from fictional model-training input.

Automated Bicep and classifier setup make initial deployment reproducible, but
the durable pending marker intentionally requires operator investigation
instead of risking duplicated or ambiguous service operations.

## Consequences

### Positive

- Staff can start from an uploaded document and receive a suggested type and
  selected values in its existing review.
- Missing documents remain visible and do not block application submission.
- Classification, extraction, correction and verification stay distinct.
- Document access and analysis remain behind staff authorization and a
  single application owner.
- The classifier can be provisioned and prepared from repository automation
  without manually uploading training data.
- F0 is used without silently falling back to a paid tier.

### Negative

- Staff must verify every suggestion; the prototype gives no assurance of
  accuracy, authenticity or suitability for lending decisions.
- Classification and, for recognized types, extraction make separate service
  calls and consume F0 analysis allowance. Training storage and transactions
  also have cost implications.
- Document bytes leave the application's storage boundary for processing by
  the Azure service. Azure operation-result deletion is attempted but not
  guaranteed.
- F0 availability, quotas and service behavior are region- and subscription-
  dependent. Live Azure deployment and analysis remain unverified.
- Failed or uncertain classifier setup can block subsequent automated runs
  until an operator checks service state and explicitly recovers it.

## Alternatives considered

### Continue manual-only review

Rejected as the only workflow because it does not provide the requested
classification and value suggestions. Manual correction and verification
remain required.

### Automatically analyze on upload or in the background

Rejected for this prototype. Staff should explicitly select which document to
send for analysis, and users should not infer that upload triggers automated
processing.

### Store training samples with customer documents

Rejected because synthetic training input and private customer documents have
different access, lifecycle and processing requirements.

### Treat a classifier score as verification

Rejected. Confidence is not calibrated; an unfamiliar document can be assigned
a known class with a high score. Verification is a separate staff action.

## Production requirements

Before any real-data processing, obtain approved privacy, security, legal and
supplier assessments for data classification, residency, service terms,
retention, deletion, consent, audit, access and incident response. Validate
representative and lawfully sourced data, calibrate thresholds, test unknown
documents and difficult scans, monitor drift and errors, and define a human
review and correction policy. Select production networking, capacity, quotas,
cost limits, operational ownership, alerts and recovery based on approved
requirements. None of these requirements is satisfied by the prototype's
fictional evaluation.

See the [Document Intelligence component operations page](../components/infrastructure/document-intelligence.md),
[Mortgage API operations](../components/apps/mortgage-api.md) and
[production readiness roadmap](../production-readiness-roadmap.md).
