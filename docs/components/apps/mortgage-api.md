# Mortgage API

## Purpose

The Mortgage API is the runtime owner of mortgage applications, audit history,
outbox records and document metadata. It implements application workflows and
coordinates Product and Eligibility services.

- Azure app: `ca-pd-mortgage-api` (container image: `mortgages-api`)
- Local Aspire name: `mortgages-api`
- Project: `PD.Mortgages.Api`

## Dependencies

- Mortgage SQL database (`sqldb-mortgages` in Azure; `mortgages` locally)
- Mortgage document Blob container
- Products API
- Eligibility API
- Wake-up Service Bus queue
- Hosted draft-maintenance service

## Startup

1. Configure Serilog and optional tracing.
2. Validate Authentication, Product, Eligibility, SQL and Blob configuration.
3. Require SQL, Azure Blob and real supporting services outside Development.
4. Apply Mortgage database migrations only when startup migrations are enabled;
   Azure disables them and uses the bootstrap job.
5. Register persistence, document storage, audit, application service and
   draft maintenance.
6. Configure ten-second timeout and resilience policy for supporting APIs.
7. Start HTTP middleware and controllers.

### Fictional demo applications

With `PrototypeDemo:SeedMortgages` enabled by Aspire or the prototype Azure
template, the API seeds these fictional examples before accepting requests:

| Journey | Examples |
| --- | --- |
| Staff | 17: seven drafts at successive saved stages, one selected-product draft with a document, four original submissions and five correction examples |
| Customer | Optional 16: seven drafts at successive saved stages, four original submissions and five correction examples, owned by one configured test account |

The stages run from an empty draft through property, applicant, finances,
consent, decision and product selection. The four original submitted cases in each
journey have respectively no documents, an unclassified document, reviewed
documents, and verified documents. The five additional submissions in each
journey demonstrate a contact correction, pending financial review, an
assessment awaiting confirmation, a confirmed review and a confirmed review
requiring follow-up. Correction histories are fictional; document details may
reflect the values before correction. Staff can also upload before submission.
Customer drafts are private to the configured account; staff can see the
submitted customer cases. Seed reviews and verification are simulated, and no
AI calls or submission notifications are generated. These examples cannot
simulate a lost submission response or real identity-provider claims.

To enable the customer examples, configure customer sign-in as described in
the [customer guide](customer-web.md#configure-customer-sign-in). In Azure set
the GitHub repository variable `PROTOTYPE_DEMO_CUSTOMER_OBJECT_ID` to the
**user object ID** of the test user in the customer external tenant (Entra
admin center, external tenant, Users, select the user, Object ID). This is not
the app registration client ID or an email address. The existing
`CUSTOMER_IDENTITY_TENANT_ID` must identify that same tenant. After changes
reach `main` and CI succeeds, run **Deploy prototype changes**; the creation
workflow also accepts the variable. Locally, set
`PrototypeDemo__CustomerTenantId` and `PrototypeDemo__CustomerObjectId` in the
environment running Aspire before starting it. Neither value is a password;
never put credentials in configuration files or chat.

**Replacement:** on first startup this version retires the previous 12 seeded
applications, including any edits and documents on those examples. Their audit
entries are retained, and document cleanup runs asynchronously. Unrelated
applications are unaffected. New examples and deleted-example tombstones are
not overwritten or recreated. If active customer examples already belong to a
different account, startup fails instead of transferring ownership; restore
the original configuration or deliberately reset the demo data before
changing accounts. Removing the setting does not remove existing customer
examples. Normal draft-retention rules still apply.

A SQL application lock serializes replicas. A partial write is retried only
when the stored PDF matches; a conflicting PDF stops startup without
overwriting it. Anonymous sessions and actual Entra registration, sign-in or
account-linking flows cannot be pre-seeded and must be tested separately. The
API default does not enable this prototype-only data.

The API does not wait for the publisher or worker before accepting requests.
The worker and publisher are separate dependencies.

## Prototype deployment

- Internal app-level HTTPS ingress
- Shared Container Apps environment
- Private endpoint for Azure SQL, including `sqldb-mortgages`
- Document private Blob endpoint
- Entra JWT bearer authentication
- Development custom header only when Development
- Managed identity for SQL and Blob
- Wake-up sender to Service Bus
- 0-to-2 replicas in cold mode, 1-to-3 in warm mode

## Scaling

Cold mode starts at zero. Warm mode starts at one. Liveness is process-only;
Mortgage readiness queries its repository, including SQL when SQL-backed.

Supported in-app resilience includes HTTP client timeout/retry policies:

- Products: ten-second total timeout across retries
- Eligibility: ten-second timeout without automatic retry
- Caller cancellation does not count as a handler circuit-breaker timeout

Production requires measured replica limits, SQL warm capacity and graceful
degradation from downstream outages.

## Authentication

- Staff: Entra bearer JWT
- Customer workload: managed identity with `MortgageCustomer` application role
- Development customer workload: development-only credential
- Products: `X-Product-Service-Key`
- Eligibility: `X-Eligibility-Service-Key`
- Wake-up queue: managed identity sender

The API validates the customer workload's role and client ID, plus staff
issuer, audience, calling client ID, scope, role and tenant/object IDs. The
trusted customer workload asserts the server-generated session actor or the
signed-in account derived from validated customer tenant and object IDs.

## Authorization

- `MortgageCaller`: customer or staff
- `MortgageStaff`: elevated staff operations
- Customers can access only applications owned by their session or account;
  submitted applications require the authenticated account owner
- Account owners can reopen submitted applications and upload documents;
  customer uploads are not permitted before submission
- Customer-started drafts are hidden from staff until submission
- Audit entries use validated actor and identity claims; staff display names,
  when present in the access token, are retained as historical snapshots.
  Authorization continues to use the stable actor ID, never the display name.
- Document uploads validate type and size
- Document review and verification require staff access; edits clear verification
- Review audit entries do not include document values
- Optimistic concurrency protects application version updates

Submitted or awaiting-information applications can be corrected only through
staff-authorized correction endpoints. Each correction stores before and after
values, a reason, staff identity and timestamp in the application snapshot;
ordinary audit events identify changed fields without recording their values.
The customer response includes current details and correction/review flags,
not the correction history or reason. Consent and the selected product cannot
be changed through this workflow.

Property and financial corrections require an indicative reassessment and
product eligibility check followed by explicit staff confirmation. A further
financial correction invalidates the current review. The original decision,
submitted product terms, submission receipt time and submission outbox event
are preserved. A confirmed review can still require follow-up; it is not an
approval. See [ADR-0023](../../adr/0023-submitted-application-corrections.md).

Staff can add and review documents after submission without changing the
submission receipt timestamp. Staff can request classification and extraction
using Azure Document Intelligence. Results are suggestions: staff must inspect,
correct and explicitly verify them. Analysis replaces the existing review and
clears verification; it uses the application's version to reject stale writes.
Audit records omit extracted values. PDF analysis rejects encrypted files and
files over two pages; PDF, PNG and JPEG analysis is limited to 4,000,000 bytes.
Uploads have separate limits.

The F0 classifier is trained on generated fictional examples and evaluated on
six fictional holdouts. Its 0.65 threshold is not calibrated; an unrelated
document may still be classified with high confidence. Only a small set of
exact key/value labels is extracted and fields can be missing or wrong. This
is a demonstration, not evidence of accuracy or document authenticity. Do not
use real customer data until privacy, security, retention, consent, accuracy
and operating requirements have been independently assessed.

The sample generator can also create fictional PDFs in a new directory:

```sh
python3 infra/document-analysis/generate-samples.py /tmp/mortgage-document-samples
```

It generates five training and two separate evaluation documents per type.
The generator alone does not provision Azure or train a model.

The API's managed identity receives Cognitive Services User on the F0 account.
Document contents are sent to Document Intelligence for classification and,
for recognized types, layout extraction. The API attempts to delete operation
results; failures are logged and deletion is not guaranteed. Consult Azure's
service retention terms before using real documents. Analysis has not been
validated against a live Azure service.

## Submission behavior

SQL-backed draft changes and applicable audit entries are transactional. A
transition to submitted also writes an outbox record in the same transaction.
A later wake-up message is sent after commit as a best-effort optimization.

Uncertain document upload or SQL outcomes retain uploaded content for
operator review. The API logs application and document IDs.

## Health and observability

| Endpoint | Behavior |
| --- | --- |
| `/health/live` | Process only |
| `/health/ready` | Mortgage storage check tagged ready |
| `/health/dependencies` | Products and Eligibility checks |
| `/health/deep` | Storage, Products and Eligibility |

Logs include request route, status, duration, trace and span IDs.
Draft maintenance runs in the API process and is not independent of replicas.
The optional shared 5xx alert is not an outbox, dependency, upload or audit
alert. No component-specific metrics exporter or independent reconciliation
alert is configured.

## Cost

- Container compute
- Mortgage SQL
- Blob storage and private endpoints
- Wake-up queue operations
- Log ingestion
- Optional tracing and alerts
- Open connections and maintenance can keep SQL active

Production needs independent maintenance, SQL capacity and a monitored
reconciliation mechanism for pending outbox events.

## Recovery

- SQL saves application, audit and outbox atomically
- SQL and wake-up delivery are not atomic
- The hourly recovery job retries pending events after a lost wake-up; failed
  jobs, outages and leases can delay recovery and require intervention.
- Existing submitted applications are not backfilled
- Historical submitted records remain readable without reconstructing old terms

## Runbook

- Check `/health/live`, `/health/ready` and dependency health
- Search by W3C trace ID
- Investigate logged application/document IDs for uncertain upload outcomes
- Drain or replay outbox events only with the documented SQL/queue safeguards
- Use expand-and-contract migration sequence
- Rollback only if migration and contract compatibility are proven

## Known gaps

- Maintenance is inside API replicas
- Wake-up delivery and scale-from-zero are not live-validated
- No complete distributed document orphan reconciliation
- No production tamper-evident audit service
- Per-replica rate limit is not distributed

## Related decisions

- [ADR-0001](../../adr/0001-domain-driven-design.md)
- [ADR-0003](../../adr/0003-boundary-layered-architecture.md)
- [ADR-0008](../../adr/0008-transactional-outbox.md)
- [ADR-0015](../../adr/0015-migration-and-release-safety.md)
- [ADR-0011](../../adr/0011-security-controls.md)
- [Deployment and notification recovery](../../azure-advanced-deployment.md#monitoring-retries-and-cost)

