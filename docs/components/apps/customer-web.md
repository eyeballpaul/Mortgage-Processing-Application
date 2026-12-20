# Customer Web

## Purpose

The customer MVC application provides the fictional customer mortgage journey:
draft creation, wizard review, document upload and submission. It owns the
browser session actor, customer sign-in and submission receipt for recovery.

- Azure app: `ca-pd-mortgage-customer-web`
- Local Aspire name: `mortgages-web`
- Project: `PD.Mortgages.Customer.Web`
- Source namespace: `PD.Mortgages.Customer.Web`

## Runtime topology

### Local Aspire

- SQL Server distributed session cache in `customer-sessions`
- Development-only credential to the Mortgage API
- Local document files owned by the Mortgage API
- Product and Eligibility calls stay internal to the Aspire network
- Aspire applies session migrations on startup

### Azure prototype

- Public HTTPS Container App ingress
- Shared Container Apps environment
- SQL session database through a private endpoint
- Data Protection keys in a dedicated Blob container
- Managed identity with the customer session and API identities
- Calls the internal Mortgage API

### Proposed production

- Approved edge/WAF in front of a private origin
- Distributed protected session store or approved customer identity design
- Warm capacity based on measured load
- Central session and abuse telemetry
- Distributed rate limiting and bot controls

## Dependencies

- Mortgage API
- `sqldb-customer-sessions` Azure SQL database
- Customer Data Protection Blob container
- Microsoft Entra External ID for customer sign-in, and managed identity for
  API workload identity

## Startup

1. Configure Serilog and optional OpenTelemetry export.
2. Add MVC, rate limiters, Problem Details and Azure Blob Data Protection.
3. Choose Memory, SQL or Redis session provider.
4. Apply SQL session migrations only if `Session:RunMigrationsOnStartup` is true.
5. Configure the typed Mortgage API client.
6. Register health checks.
7. Build and start middleware in correlation, telemetry, session and authorization order.

Out-of-process session SQL is not queried by platform liveness or readiness.
The app bypasses session middleware for health endpoints.

## Deployment

- Container image built by the deployment workflow
- Parameters in `infra/apps/mortgages-web.bicep`
- Public external ingress
- One active revision
- Registry pulls use the separate image-pull identity
- Deployment waits for public readiness in on-demand workflows

## Scaling

- Cold: minimum 0 replicas
- Warm: minimum 1 replica
- Cold maximum: 1 by the current web app configuration
- Warm maximum: 2
- 300 dynamic requests per minute are shared by all visitors on each replica
- Static requests bypass the dynamic limiter

Cold startup and SQL resume add variable delays. Warm replicas reduce app
cold starts but do not guarantee response time or warm SQL. Measure the actual
deployment rather than relying on an estimated startup time.

## Authentication

Customers may start anonymously; a random server-side session actor owns the
draft until it is saved to their signed-in account.
The customer app uses a separate Entra External ID tenant and calls the
Mortgage API using its managed identity and `MortgageCustomer` application
role. Only the trusted customer web workload can assert the account identity.

Development uses a process-scoped customer credential. It is rejected outside
Development. Browser-supplied identity or role headers are not accepted.

## Authorization

- The anonymous session owns its draft; after linking, the account owns it
- Customers can reopen their submitted applications and upload documents
- Submission is idempotent for the same owner, attempt key and application version
- A 24-hour receipt exposes only a reference and submission time. The
  reference is shared with staff and identifies the application; it does not
  itself grant access.
- Five application starts per observed IP per ten minutes per replica
- Ten dependency checks per observed IP per minute per replica

## Customer-account journey

**Prototype implementation; not approved for real customer data.** The
wizard collects plans, applicant details, finances, credit-check choice, an
illustrative DIP and product selection before account sign-in, review and
submission. An explanation after product selection describes sign-in, linking
the draft and the separate submission step. Document upload follows submission.
The demo DIP is not a lender-issued decision or a real credit check.
Progress shows four stages: estimate, mortgage choice, sign-in and saving,
and review and submission. It also shows the current page and what comes
next, with a non-interactive subflow for the active stage. Estimate substep
completion uses saved application data, including when revisiting an earlier
page; the current page remains highlighted. Signing in early can complete
the account stage out of order. Supporting documents are described separately
as an activity after submission, not as another upfront stage.

The journey is:

1. Let a customer start the initial assessment, see the illustrative DIP and
   choose a product without registering. Offer sign-in or registration sooner
   for anyone who wants to save and return on another device. Explain that an
   anonymous draft depends on the current browser session and can be lost.
2. Before progressing to submission, require sign-in or registration with a
   separate Microsoft Entra External ID customer tenant using email and
   password. Staff continue using the existing workforce tenant. After the
   customer chooses sign-in to save, the draft is linked automatically; without
   JavaScript, the customer can continue manually. A failed or uncertain save
   offers a retry without clearing the browser session. Link only after
   verifying control of the active session and authenticated account; matching
   an email address alone is not proof of ownership.
3. Show a review page and require an explicit submit action. Registering or
   signing in must not itself submit the application.
4. After submission, allow the signed-in customer to upload documents, return
   later and see their application and document status. Define which documents
   are required and when the application is ready for staff review. Show
   missing identity, income and address document types; do not block
   submission or staff review while documents are missing. Customers cannot
   edit submitted details themselves.

The submission receipt explains that no lender receives the application or
customer notification, and points to the account and document checklist.
The account list identifies the next action for each application.

When staff correct submitted details, the account list and document checklist
show a correction notice. The checklist shows the current application details
and whether a financial correction awaits review or requires follow-up. It
does not expose the staff-only reason or previous values. The prototype does
not send an automatic correction notification, and changing the application
email does not change the customer's sign-in identity.

Customer-started drafts are hidden from staff until submission. Staff-created
drafts remain available to staff.

The API uses durable account ownership based on validated tenant and object
IDs, concurrency-protected draft transfer, cross-account isolation for
application and document operations, and a safe retry path. Preserve the
distinction between an application being submitted and its documents being
complete. Existing anonymous data is not required to be migrated for the
prototype reset.

The earlier manual linking flow was exercised with a live external tenant.
On 20 December 2026, automatic linking and a fictional customer-to-staff
submission, PNG upload, document review and correction journey were also
exercised on Azure. A later two-account check verified the first account's
application was not listed or openable by the second and its document was
not downloadable from a separate draft. Failure recovery remains unvalidated
live; an isolated SQL browser test covers a simulated lost submission response.

## Configure customer sign-in

The customer tenant is separate from the staff workforce tenant. Follow
[Microsoft's External ID web-app sample](https://learn.microsoft.com/en-us/samples/azure-samples/ms-identity-ciam-dotnet-tutorial/ms-identity-ciam-dotnet-tutorial-1-sign-in-aspnet-core-mvc/):

1. In the Entra admin center, create an **external** tenant and switch to it.
   Record its directory (tenant) ID and tenant subdomain.
2. Register a single-tenant web application for the customer site. Record its
   application (client) ID. Add the exact public customer URL followed by
   `/signin-oidc` as a **Web** redirect URI; add
   `https://localhost:7136/signin-oidc` for local testing if needed. Configure
   the front-channel logout URL as the corresponding `/signout-oidc` URL.
3. Create a sign-up/sign-in user flow using email with password and associate
   the application with it. Collect **Display Name** as a required user
   attribute. Create a client secret and record its expiry. Keep its value out
   of source control and logs.
4. In GitHub repository **Settings → Secrets and variables → Actions**, set
   variables `CUSTOMER_IDENTITY_TENANT_ID`, `CUSTOMER_IDENTITY_CLIENT_ID` and
   `CUSTOMER_IDENTITY_INSTANCE` (for example
   `https://your-subdomain.ciamlogin.com/`). Set the secret
   `CUSTOMER_IDENTITY_CLIENT_SECRET`. Supply all four or none.
5. After the changes are on `main`, run **Deploy prototype changes** to
   reconcile application configuration as well as images. An image-only
   release does not configure these settings. Confirm the workflow succeeds,
   then test registration, linking, submission, sign-out, sign-in again and
   uploads with fictional data. Without configuration, sign-in returns 503
   and submission is unavailable.

For optional applications owned by a specific test account, configure that
user's object ID as described in the
[fictional demo application guide](mortgage-api.md#fictional-demo-applications).
Those examples do not exercise registration or anonymous-draft linking.

For local development set `CustomerIdentity:Enabled` to `true`, and supply
`CustomerIdentity:Instance`, `TenantId`, `ClientId` and `ClientSecret` through
environment variables or another secure configuration provider, not checked-in
settings. Environment variable names use double underscores, for example
`CustomerIdentity__ClientSecret`. The instance is the external tenant's
`ciamlogin.com` URL. Rotate the secret before it
expires: create a replacement in Entra, update the GitHub secret, reconcile
the app, verify sign-in, then revoke the old secret. For production use,
replace prototype client secrets with an appropriate stronger credential.

Customer account identity uses the validated tenant and object IDs, accepting
both standard and Microsoft-mapped claim names. The navigation shows the
signed-in customer's display name when the identity provider supplies it, or
"Signed in" when no name is available. Registration, sign-in and manual
linking of one draft were exercised against a live external tenant on
19 December 2026. The fictional journey on 20 December exercised automatic
linking and submission. A later live check exercised sign-out and limited
cross-account isolation; failure recovery was tested only in an isolated
environment. Both test accounts initially showed "Signed in as unknown":
the customer user flow collected email only, and the first account's directory
display name was "unknown". On 20 December, the flow was updated to require
**Display Name**, and the first account's profile was corrected. Its header
showed the updated name after signing out and in. The new registration flow
has not yet been exercised end to end. Microsoft documents attribute
collection in its
[customer user-flow guide](https://learn.microsoft.com/en-us/entra/external-id/customers/how-to-user-flow-sign-up-sign-in-customers).
Changing sign-up collection does not correct existing profiles; update those
in the customer tenant and sign in again to refresh their claims.

Before real customer data is used, assess MFA, account recovery and abuse
prevention; data minimisation and retention; document malware scanning; privacy
notices; and the need for a data protection impact assessment. An email sign-in
alone does not verify a customer's real-world identity. The illustrative
decision and prototype document analysis are not suitable for real lending.

### Public lender examples

Checked on 19 December 2026; these public pages describe different journeys,
not a universal standard. They do not establish every step or authentication
control, and none of the journeys was completed for this comparison.

- [Santander](https://www.santander.co.uk/personal/mortgages/get-a-decision-in-principle)
  offers an online decision in principle and says an emailed application
  reference can be used to continue or start a full application.
- [Nationwide](https://www.nationwide.co.uk/mortgages/decision-in-principle)
  says customers receive a Mortgage Hub link after the decision and log in
  there to continue.
- [Lloyds](https://www.lloydsbank.com/mortgages/agreement-in-principle.html)
  offers an online agreement in principle and a login to resume a started
  journey. Its guidance does not establish exactly when registration occurs.
- [HSBC](https://www.hsbc.co.uk/mortgages/how-to-apply/) says online full
  applicants need the username and password set up when getting their decision
  in principle; the exact point within that process is not specified.
- [NatWest](https://www.natwest.com/mortgages/applying-for-a-mortgage/application-help.html)
  describes sign-in for access and continuation, as well as a registration
  email for a joint applicant. Its guidance does not establish the main
  applicant's exact registration point.

## Health and observability

| Endpoint | Current behavior |
| --- | --- |
| `/health/live` | Process-only ASP.NET health response; no SQL |
| `/health/ready` | Process-only ASP.NET health response; no SQL |
| `/health/dependencies` | Operator key; Mortgage API dependencies |
| `/health/deep` | Operator key; session store and Mortgage API deep checks |

Application logs include service name, route, status, duration and trace IDs.
Avoid applicant data and secrets in log fields.

Optional OTLP export sends 10% sampled root traces when configured.

## Alerting

The optional shared Azure scheduled query detects more than four matching
HTTP 5xx logs across apps in five minutes; it is not customer-specific.
It does not detect:

- failed deep dependency checks
- staff sign-in failures
- document upload reconciliation problems
- logging outage

Production requires independent synthetic customer journeys and availability,
latency and replica alerts.

## Cost

- Container compute in cold or warm mode
- Shared environment cost
- SQL session database consumption
- Blob requests and Data Protection key storage
- Log Analytics ingestion
- Optional OTLP collector and 5xx alert
- Deep checks can wake SQL and dependencies

Production replacements include warm capacity, distributed abuse protection,
private origin, and centrally retained telemetry.

## Recovery

- Losing the customer session prevents draft and receipt recovery
- Existing cookies and sessions depend on Data Protection key and SQL continuity
- Session cache data is not mortgage application data
- Database backup and restore must preserve the selected session data lifecycle

## Operational runbook

- Use the [prototype workflows](../../AZURE_PROTOTYPE_GUIDE.md#run-the-workflows)
  and choose [cold or warm mode](../../deployment-modes.md)
- Check `/health/live` and `/health/ready`
- Use `/health/deep` only with the operator key
- Search `ContainerAppConsoleLogs_CL` by trace ID
- Rotate session secrets or Data Protection only in a maintenance plan
- Delete prototype resources only after checking for required session or draft data

## Known gaps

- In-process rate limiting is replica-local
- Session cache and Data Protection availability are not evidence of end-to-end
  customer availability
- Public ingress is not a production WAF boundary
- Unlinked anonymous drafts cannot be recovered after loss of their browser session
- Staff-to-customer journey validation is incomplete

## Related decisions

- [ADR-0005](../../adr/0005-mvc-web-and-internal-api.md)
- [ADR-0010](../../adr/0010-identities-and-authentication.md)
- [ADR-0007](../../adr/0007-document-and-session-persistence.md)
- [ADR-0013](../../adr/0013-cold-and-warm-deployment-modes.md)
- [ADR-0014](../../adr/0014-observability-and-health.md)

