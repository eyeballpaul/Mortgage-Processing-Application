# API reference

These are internal prototype APIs, not a public lender API. In Azure they use
internal app-level ingress in the shared Container Apps environment. Products,
eligibility and decisions are fictional. Use fictional data only.

For exact request and response types, validation and status codes, see the
[Mortgage contracts](../PD.Mortgages.Contracts/MortgageRequests.cs),
[Mortgage responses](../PD.Mortgages.Contracts/MortgageResponses.cs),
[correction contracts](../PD.Mortgages.Contracts/ApplicationCorrectionContracts.cs),
[Products controller](../PD.Products.Api/Controllers/ProductsController.cs),
and [Eligibility contracts](../PD.Eligibility.Contracts/EligibilityContracts.cs).
There is no general `data` response envelope.

## Authentication

- **Mortgage API:** `MortgageCaller` authorizes the customer workload or a
  delegated staff caller. Staff-only actions also require `MortgageStaff`.
  The customer web app supplies a server-side session actor and, after
  sign-in, a validated account actor. The API trusts these only from the
  authorized customer workload, never directly from a browser. Azure uses Entra
  tokens and the configured roles; Development can use a development-only
  customer credential. See [identity and secrets](components/infrastructure/identity-and-secrets.md).
- **Products API:** `/api` requests require `X-Product-Service-Key` when the
  key is configured; outside Development the key is required.
- **Eligibility API:** `/api` requests require `X-Eligibility-Service-Key`.
  Its key must be at least 32 characters.

These keys are separate. Do not put keys or tokens in URLs, source, logs or
shared examples. Matching keys must be configured on caller and service;
rotation currently requires coordination because overlapping keys are not
supported. Health endpoints have different access rules; see [health checks](HEALTH_CHECKS.md).

## Mortgage API

Base path: `/api/v1/mortgages`. `{id}` and `{documentId}` are GUIDs.
See the [applications controller](../PD.Mortgages.Api/Controllers/MortgageApplicationsController.cs)
and [corrections controller](../PD.Mortgages.Api/Controllers/MortgageCorrectionsController.cs)
for response and authorization details.

| Method and path | Purpose |
| --- | --- |
| `POST /` | Create an empty customer draft; returns `201` and the application |
| `POST /staff` | Create a staff draft; staff only |
| `GET /{id}` | Read an owned application |
| `GET /customer/applications` | List applications owned by the authenticated customer account |
| `POST /customer/applications/{id}/transfer` | Link the current session's draft to the authenticated customer account |
| `GET /staff/{id}` | Read as staff |
| `GET /staff` | Staff search; accepts `search`, `status`, `page`, `pageSize` |
| `GET /staff/{id}/audit` | Staff audit history; accepts `page`, `pageSize` |
| `GET /staff/{id}/corrections` | Staff-only correction and financial review history |
| `POST /staff/{id}/corrections` | Correct submitted details with a reason; staff only |
| `POST /staff/{id}/corrections/reassess` | Run an indicative assessment and product check after a financial correction; staff only |
| `POST /staff/{id}/corrections/confirm-review` | Confirm review of the latest assessment; staff only |
| `DELETE /{id}` | Delete a draft |
| `PUT /{id}/applicant` | Save `firstName`, `lastName`, `email`, `phoneNumber` |
| `PUT /{id}/qualification` | Save `propertyValue` and `deposit` |
| `PUT /{id}/finances` | Save income, monthly commitments and employment type |
| `PUT /{id}/consents` | Save `creditCheckConsent` |
| `POST /{id}/decision` | Generate a fictional indicative decision |
| `PUT /{id}/product` | Select `productId` |
| `POST /{id}/documents` | Add a document using `fileName` and base64 `contents` |
| `GET /{id}/documents/{documentId}` | Download document bytes |
| `GET /staff/{id}/document-reviews` | Read staff document checklist and review state |
| `PUT /staff/{id}/document-reviews/{documentId}` | Save staff-selected document type and values |
| `PUT /staff/{id}/document-reviews/{documentId}/verification` | Verify or unverify a staff-reviewed document |
| `POST /staff/{id}/document-reviews/{documentId}/analysis` | Ask Document Intelligence for a type/value suggestion; staff only |
| `POST /{id}/submit` | Submit a staff application; staff only |
| `POST /{id}/customer-submission` | Submit using a `submissionKey` GUID |
| `GET /{id}/submission-receipt` | Recover receipt using `X-Submission-Key` |
| `GET /products` | List products via Mortgage API |
| `GET /{id}/eligible-products` | List eligible products for an application |
| `GET /products/{id}` | Read a product via Mortgage API |

The customer and staff web apps display a formatted reference derived from
the application GUID. The staff `search` parameter accepts that complete
reference or a GUID; API path parameters still require GUIDs. In particular,
the receipt response's `reference` is a GUID, which Customer Web formats for
display. Neither form grants access.

Application responses may include `createdByEmployeeName`, audit events may
include `actorDisplayName`, and document reviews may include `verifiedByName`.
These nullable values are snapshots of a validated staff access token's
`name` claim when available; records written from tokens without that claim
do not have them. The corresponding actor IDs remain authoritative for identity
and authorization. See the [staff display guidance](components/apps/staff-web.md#document-review).

Draft updates, deletion, decision generation, document upload and submission
require `X-Expected-Version` with the current application version. On a
conflict, reload the application before deciding whether to retry. Customer
submission retries use the same account, submission key and application
version. A receipt can be recovered for 24 hours by that account. Customer
uploads are allowed only after submission, and staff cannot see customer drafts.
An uncertain upload or submission needs investigation rather than blind replay.
Document review endpoints also require `X-Expected-Version`; analysis is
staff-only, can consume the F0 analysis allowance and returns `204` when the
suggestion has been saved. Staff must inspect and verify suggestions. See the
[Document Intelligence operations page](components/infrastructure/document-intelligence.md)
for data handling and prototype limitations.

Correction mutations also require `X-Expected-Version`. Correction requests
must include every editable value and a reason; consent and product selection
are excluded. Alongside the current application details, the customer response
exposes only the correction date and review flags, not staff correction history
or reasons. Property and financial changes require a separate assessment and
product check, followed by staff confirmation; contact-only changes leave the
existing review state unchanged. A later financial correction invalidates the
assessment, even if it has not yet been confirmed. See the
[staff correction workflow](components/apps/staff-web.md#correcting-submitted-details).

For example, after authentication and draft creation, a qualification update
has this shape:

```http
PUT /api/v1/mortgages/{id}/qualification
Content-Type: application/json
X-Expected-Version: <current-version>

{"propertyValue": 350000, "deposit": 50000}
```

Successful updates return `204`. Input and authorization failures must be
handled; error responses vary by endpoint and are not universally wrapped in
the same format.

## Products API

Base path: `/api/v1/products`.

| Method and path | Purpose |
| --- | --- |
| `GET /` | List products |
| `GET /eligible?propertyValue=350000&deposit=50000` | List products for the inputs |
| `GET /{id}` | Get a product |
| `GET /{id}/eligibility?propertyValue=350000&deposit=50000` | `204` if eligible, `404` otherwise |

Invalid eligibility inputs return `400`; a missing product returns `404`.

## Eligibility API

`POST /api/v1/eligibility/assess` accepts:

```json
{
  "propertyValue": 350000,
  "deposit": 50000,
  "annualIncome": 65000,
  "creditCheckConsent": true
}
```

The response contains the indicative outcome, requested amount, optional
maximum borrowing, assessment time and rule version. Invalid ranges return a
validation problem. This does not contact a credit agency or lender and is not
a real lending decision.
