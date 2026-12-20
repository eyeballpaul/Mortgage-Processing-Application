# Staff Web

## Purpose

The staff MVC application provides Entra-sign-in staff application lookup,
review and audit operations. It has no independent SQL database.

- Azure app: `ca-pd-mortgage-staff-web` (container image: `mortgages-staff-web`)
- Local Aspire name: `mortgages-staff-web`
- Project: `PD.Mortgages.Staff.Web`

## Runtime topology

### Local

- Development starts with Aspire
- Sign-in uses configured Entra settings
- Calls the local Mortgage API
- No staff database

### Azure prototype

- Public HTTPS ingress
- Shared Container Apps environment
- Staff Data Protection keys in a separate private Blob container
- Delegated Entra OIDC sign-in
- Calls the internal Mortgage API
- No SQL or document data roles

### Proposed production

- Approved managed-device/private workforce access
- MFA and Conditional Access
- Private or edge-restricted staff origin
- Shared protected token cache and session store if required
- Central privileged-action logging and break-glass controls

## Dependencies

- Microsoft Entra ID
- Mortgage API
- Staff Data Protection Blob container
- Container network and image registry

## Startup

1. Validate Entra tenant, client ID and client secret.
2. Validate the Blob Data Protection URI outside Development.
3. Configure OIDC authorization-code flow and delegated API scope.
4. Install secure HTTP-only staff cookies.
5. Configure the staff role and tenant/object claim policy.
6. Configure the typed Mortgage API client.
7. Start MVC routes and health endpoints.

## Scaling

- Cold: minimum 0 replicas
- Warm: minimum 1 replica
- Current prototype maximum is 1 in cold mode and 2 in warm mode
- Platform probes are process-only
- The in-memory token cache is lost on restart or replica change

## Authentication

- Entra OpenID Connect authorization code flow
- Tenant and client IDs must be valid GUIDs
- Staff client secret is required locally and in Azure
- Delegated scope: `Mortgage.Staff`
- Required role: `MortgageStaff`
- Required tenant and object claims are applied

## Authorization

The API independently validates the staff bearer token. The staff web app does
not grant API access merely by rendering an authenticated page.

The staff app requires:

- authenticated user
- `MortgageStaff` role
- tenant claim
- object claim

The API also validates issuer, audience, calling client ID and tenant/object IDs.

## Staff application journey

The staff wizard groups its eight steps into **Details**, **Assessment &
mortgage**, **Documents** and **Review & submit**, with the current group's
steps shown beneath. Progress reflects saved application data, including
recorded consent choices; navigation to later steps still requires the
preceding information. Completed sections can be reopened, but leaving a page
using a progress link does not save edits on that page.

The application list offers a submitted-status filter and a next-action link
for each result. For submitted records, it shows uploaded and unverified
document counts; it is ordered by last update, not by an automated priority.
Corrections and financial reviews preserve a submitted application's original
submission timestamp, so they do not move it to the top of the list.

Documents are optional before submission. The progress display shows the
number added, not whether documents were reviewed or deliberately skipped.
Review and submission remain separate from the customer sign-in journey.

### Correcting submitted details

Open a submitted application and choose **Correct submitted details**. Enter a
reason and save the correction. The original values, each subsequent change,
staff identity and time remain in staff-only correction history. Customers see
the current details and a notice that a correction was made. Changing an email
here does not change the customer's sign-in identity.

Property and financial changes require staff to run a fresh indicative
assessment and product check, review the result and explicitly confirm it.
The original submission decision and product terms are preserved as recorded
at submission. Changed
or unavailable product terms, a result outside the indicative range, and a
decision without a credit check require follow-up; confirmation does not mean
approval. The prototype flags follow-up but has no separate resolution
workflow or automatic customer notification.

## Administration

The **Admin** page requires both `MortgageStaff` and `MortgageAdmin` roles on
the Staff Web enterprise application, plus the usual tenant and object claims.
The Mortgage API separately requires its own `MortgageStaff` assignment.
Ordinary staff access and the staff `/health/deep` endpoint do not require
the admin role.

An Entra administrator must ensure the Staff Web registration has an enabled
app role with display name `Mortgage Admin`, value `MortgageAdmin` and allowed
member types **Users/Groups**. Scripted bootstrap registrations include the
role, but do not assign it automatically. In **Enterprise applications →
Staff Web → Users and groups**, assign `MortgageAdmin` to each intended
administrator in addition to their `MortgageStaff` assignment. Have
them sign out and back in to refresh their claims. Admin page access does not
grant Azure portal or GitHub permissions.

The customer check sends the `OPERATOR_HEALTH_KEY` server-to-server over HTTPS
to the Azure-generated hostname of the customer app. Deployment verifies the
app and its environment before configuring the hostname. Redirects are not
followed; the key is not displayed in the browser. The key is stored as a
Container Apps secret in both web apps. If absent, the page reports that the
check is not configured. After changing the key, deploy both web apps so they
agree; inspect deployment failures before retrying. Checks may wake services
and incur costs, and do not verify notification delivery.

In local Aspire Development, the check targets the local customer app over
HTTPS. Aspire generates a fresh operator key when it starts and supplies it to
both web apps; it does not use the Azure key. Restart Aspire to regenerate it.

## Document review

Staff can open document review from any step of a draft or from a
submitted application. They can upload documents, assign proof-of-address,
proof-of-income or proof-of-identity types, enter values and verify or unverify
the review. Changing a review clears its verification. The checklist shows
missing types; missing documents do not block submission. Verification records
a staff review and does not establish authenticity.

The [customer-account journey](customer-web.md#customer-account-journey)
allows customer uploads after submission. Customer-started drafts are hidden
from staff until submission; staff-created drafts remain visible. Missing
identity, income and address documents do not block staff review. Deleted
staff-created drafts retain searchable audit history; deleted customer drafts
are not exposed through staff audit lookup.

Customer and staff screens use the same application reference. It encodes the
complete application ID, so it remains stable and does not rely on an
ambiguous short prefix. Staff can search or find retained audit history using
the reference or the full original ID. References identify records; they do
not grant access.

Staff activity records the display name from the validated API access
token when its `name` claim is present, alongside the actor ID.
Creator and verifier names are snapshots from the time of the action. Records
without a name show the current user's name when their identity
matches, otherwise “Staff member unavailable”; demo, system and customer
activity is labelled accordingly. Audit history retains the technical actor ID
under its details. No directory lookup or additional directory permissions are
used, and missing names cannot be recovered automatically.

Select **Analyse** to suggest a type and supported values. This replaces the
current review and clears its verification; save or verify corrections after
checking the source document. The classifier was trained only on fictional
examples and can confidently misclassify unrelated documents or omit values.
It is a prototype and has not been validated against live Azure.
Each document shows its current assigned type, verification and saved analysis,
including the score and any supported values found. An unclassified result may
reflect a low score or an unsupported classifier type; its exact cause is not
stored. The latest analysis request's success or error appears on that document
after the request, but failed attempts are not saved as history. Saving a
manual review clears the saved analysis details.

## Observability

| Endpoint | Behavior |
| --- | --- |
| `/health/live` | No dependency checks |
| `/health/ready` | No dependency checks |
| `/health/deep` | Requires staff authentication and calls the Mortgage API |

Staff cookies and in-memory tokens require caution in logs. Never log bearer
tokens or client secrets.

The optional shared 5xx alert does not detect sign-in failures or unavailable
staff journeys. There is no staff-specific alert or metrics exporter. Production
needs owned sign-in, authorization, latency and synthetic-journey alerts.

## Cost

- Warm/cold Container App compute
- Data Protection Blob storage
- Entra and log dependencies
- Shared environment and logging cost

Production adds private access, SIEM, MFA and token-cache infrastructure.

## Runbook

- Check Entra app callback URIs after redeployment
- Check staff sign-in and the `MortgageStaff` role
- Rotate the staff client secret as a coordinated credential operation
- Search logs using the correlation or trace ID
- After restart, expect staff users to authenticate again
- Follow [staff sign-in troubleshooting](../../azure-advanced-deployment.md#staff-sign-in-troubleshooting)
  and review callbacks and secret rotation before redeploying

## Known gaps

- Staff ingress is public
- Token cache is replica-local
- No protected break-glass process
- No maker-checker workflow
- No production support or on-call ownership

## Related decisions

- [ADR-0010](../../adr/0010-identities-and-authentication.md)
- [ADR-0011](../../adr/0011-security-controls.md)
- [ADR-0017](../../adr/0017-production-target-and-prototype-limitations.md)

