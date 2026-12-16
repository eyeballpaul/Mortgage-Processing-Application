# Azure Document Intelligence

## Purpose and ownership

Azure Document Intelligence classifies staff-selected mortgage documents and
suggests a small set of values. The Mortgage API owns documents, review state,
authorization and audit history. This Azure resource is only an analysis
dependency; its suggestions are not mortgage decisions or evidence that a
document is authentic.

## Prototype resources

| Resource | Prototype configuration |
| --- | --- |
| Document Intelligence | F0 `FormRecognizer` account named by `AZURE_DOCUMENT_INTELLIGENCE_ACCOUNT`; system-assigned identity; local/key authentication disabled |
| Classifier | `mortgage-prototype-v1`; classes `proof-of-address`, `proof-of-income` and `proof-of-identity` |
| Training storage | Separate LRS storage account named by `AZURE_TRAINING_STORAGE_ACCOUNT`; `classifier-training` private container; anonymous and shared-key access disabled |

Foundation Bicep provisions both accounts. The training account has public
HTTPS networking because the F0 Document Intelligence service must read the
training data; Azure RBAC, not anonymous access or storage keys, authorizes the
deployment identity and the AI system identity. Never put customer documents
in the training account. The training-account name is globally unique;
if it is unavailable, deployment must fail for operator resolution rather than
adopting an unrelated account. Neither account changes with cold/warm mode.

## Initial authorization

The standard initial setup runs the scoped permission configuration during
finalization. For an existing installation, an Azure role administrator must
run the permission update described in the
[prototype guide](../../AZURE_PROTOTYPE_GUIDE.md#prototype-document-analysis)
before the create or deploy-changes workflows. It grants the deployment
principal and Mortgage API identity Cognitive Services User, and the
Document Intelligence system identity Blob Data Reader on the training
container. The deployment principal receives Blob Data Contributor for sample
uploads. Existing unknown RBAC conditions are displayed and preserved; do not
approve an update unless the current condition and proposed additions are
understood.

## Deployment and classifier setup

The GitHub cold/warm creation workflows and the **Deploy prototype changes**
reconciliation run `infra/document-analysis/train-classifier.py` after
foundation deployment. It generates 15 fictional training PDFs and six
fictional evaluation PDFs. For an absent classifier it generates Layout
results, uploads each training PDF and its `.ocr.json` result, and trains the
custom classifier. It evaluates the six holdouts before writing the readiness
marker. If the classifier exists with a matching readiness marker, the script
skips training and evaluation. If it exists without a readiness marker, it
evaluates it against the current fictional holdouts. New readiness markers
record the confidence threshold. Markers for the previous 0.70 threshold and
legacy markers, which required 0.85, remain valid because they are stricter
than the current 0.65 threshold. Other mismatched markers require operator review.

The training account stores sample PDFs, OCR JSON, a readiness marker and a
pending marker. A pending marker without a matching ready marker blocks
retries after uncertain operations. Do not remove it or retry training blindly:
inspect classifier state, operation history, training blobs and quota first.
The deployment scripts delete the training account but retain the F0 account
and classifier. Recreating the training account removes readiness state, so a
subsequent deployment may re-evaluate the retained classifier.

The interactive quickstart deploys the resources but does not train the
classifier. Run a cold/warm creation workflow or **Deploy prototype changes**
after permissions are ready.

Local Aspire does not configure a Document Intelligence endpoint or classifier.
The analysis action is intended for a deployed environment after classifier
setup; local calls without this configuration return an unavailable error.

## Runtime and data flow

1. A staff member chooses **Analyse document** in Staff Web.
2. The staff web sends an antiforgery-protected request to the staff-only
   Mortgage API endpoint with the expected application version.
3. The API checks staff authorization, retrieves the stored document, and
   sends its bytes to Document Intelligence using the Mortgage API managed
   identity.
4. The API classifies the document. For a recognized class at or above the 0.65
   threshold it also calls `prebuilt-layout` with key/value extraction enabled.
5. The API stores only selected mapped values, type, classifier ID, score and
   analysis time in the existing document review. Analysis replaces any
   previous review and clears verification. The application version check
   prevents stale writes.
6. Staff inspects the document and result, corrects the review if necessary,
   and explicitly verifies it.

The API polls up to 30 times at two-second intervals and configures a 75-second
HTTP request timeout. It attempts to delete Azure operation results after
polling; deletion is not guaranteed.

The API accepts PDF, PNG and JPEG for analysis, up to 4,000,000 bytes. It
rejects encrypted, malformed and more-than-two-page PDFs rather than silently
truncating them. Existing upload limits may differ. The classifier is closed
set and the 0.65 score threshold is not calibrated; an unrelated document can
still receive a high score. Extracted values can be missing or wrong.
The current extraction allowlist maps `GrossPay` and `PayPeriod` for income,
`Address` and `DocumentDate` for address, and `DocumentKind` and `ExpiryDate`
for identity. Other labels and duplicate values are not stored.

The API attempts to delete Azure operation results after polling. Deletion is
not guaranteed; failures are logged. No live Azure analysis, retention test or
real-document accuracy validation has been completed. Do not use real customer
documents.

## Authentication and authorization

- Staff authorization is enforced in the web app, staff API policy and
  application service.
- The Mortgage API identity has Cognitive Services User on the F0 account.
- The deployment identity has Cognitive Services User on the F0 account and
  Blob Data Contributor on the training storage account.
- The Document Intelligence system identity has Blob Data Reader on the
  training container only.
- Azure calls use Entra tokens; no Document Intelligence key or storage key is
  configured.
- The Document Intelligence endpoint is public HTTPS. The prototype has no
  private endpoint or dedicated outbound firewall for this dependency.

## Observability and operations

Analysis errors return a safe service-unavailable response. API logs may
include application/document identifiers for operational diagnosis, but must
not include document contents, extracted values, access tokens or secrets.
Operation-result deletion failures log a warning and status. Training failures
are surfaced as failed deployment output. There is no dedicated quota,
classifier-quality, analysis-failure or deletion-failure alert.

For a failed setup, inspect the GitHub workflow output, F0 account health and
quota, Document Intelligence operation history, and the training container's
pending/ready markers before deciding whether to recover. Do not expose
customer data in support tickets or logs.

## Cost

- F0 is used without automatic paid-tier fallback.
- Custom classifier training is performed only when the classifier is absent;
  subsequent creation evaluates six fictional holdouts when the readiness
  marker is missing.
- Each staff analysis makes one classifier request and, for a recognized
  class, one Layout request. F0 page limits and allowances apply.
- Training storage, Blob transactions and any exceeded or changed service
  allowances can affect cost. Check current regional Azure limits and pricing.

## Production requirements

Before any real-data use, obtain privacy, security, legal and supplier approval
for data location, processing, retention, access, deletion, incident response
and model use. Validate representative lawful datasets; calibrate thresholds;
test unknown classes, document tampering, poor scans, multilingual and
multi-document inputs; define human review and correction controls; establish
accuracy monitoring, quota/cost budgets and failure alerts; and select an
approved production service tier and network path. The prototype classifier
and its fictional evaluation provide no accuracy evidence for real documents.

See [ADR-0019](../../adr/0019-staff-mediated-document-analysis.md) for the
decision rationale and [Mortgage API operations](../apps/mortgage-api.md) for
the owning component.
