# PD Mortgages

A .NET 11 demonstration of a UK mortgage submission journey. The figures, products and decisions are fictional: no lender or credit-check integrations are connected. Do not use real customer data.

The customer and staff journeys record an optional credit-check choice. Declining it does not prevent an application from continuing.

## Prototype status

This is a fictional-data prototype, not a production-ready mortgage service.
Live Azure scaling, recovery and notification delivery need further validation.
See the [productionisation roadmap](docs/production-readiness-roadmap.md) for
the major limitations and [documentation index](docs/INDEX.md) for current guides.

---

## Start here

1. **Status Overview:** Read [QUICK_START_GUIDE.md](QUICK_START_GUIDE.md) (5-10 min, pick your role)
2. **Run locally:** follow [Local development with Aspire](#local-development-with-aspire).
3. **Deploy to Azure for the first time:** follow the
   [setup-from-scratch guide](docs/azure-setup-from-scratch.md), which has
   separate scripts for a fresh Entra/GitHub setup and recovery/retry of Azure resources.
4. **Create or remove an already configured Azure prototype:** use the
   [on-demand workflow instructions](docs/AZURE_PROTOTYPE_GUIDE.md#run-the-workflows).
5. **Configure on-demand workflows:** follow the
   [one-time setup guide](docs/azure-on-demand-setup.md).
6. **Use the manual quickstart or troubleshoot notifications:** see the
   [advanced deployment guide](docs/azure-advanced-deployment.md).
7. **Understand the components:** read the [architecture guide](docs/architecture.md).
8. **Plan production deployment:** read the
   [productionisation roadmap](docs/production-readiness-roadmap.md).
9. **Report a security issue:** follow the private
   [security reporting instructions](SECURITY.md).

Azure resources cost money while they exist. A budget sends alerts; it does not
stop charges. Deleting prototype resources also permanently deletes their data.

## Project layout

The [solution](PD.Mortgages.slnx) groups projects by Mortgages, Products,
Eligibility, Notifications, User Interfaces and Hosting. These are solution folders for
navigation; the individual project folders remain at the repository root.
In the User Interfaces group, the customer and staff web projects are
[PD.Mortgages.Customer.Web](PD.Mortgages.Customer.Web/) and
[PD.Mortgages.Staff.Web](PD.Mortgages.Staff.Web/).
The customer project's assembly and source namespace remain
`PD.Mortgages.Web` to preserve its existing application identity and telemetry.
Azure app and image names are unchanged. See the
[project grouping](docs/architecture.md#project-grouping) for what each group contains.
The Aspire host is now [PD.AppHost](PD.AppHost/); its user-secrets ID is
unchanged, so existing local settings remain available under the same account.

## Architecture

The customer and staff MVC apps call the internal **Mortgage API**; neither connects to the mortgage database or document storage. The API owns the application service, mortgage and audit data and document storage, and calls the internal Products and stateless Eligibility APIs. The customer app owns a separate SQL database for its distributed session cache. The staff app has no database because it has no independent data to persist. Both apps use separate Blob-backed Data Protection key stores in Azure.

The rationale, alternatives and consequences of major choices are recorded in
the [Architecture Decision Records](docs/adr/README.md).

For one-place component runbooks and operational detail, use the
[Component Operations Catalog](docs/components/README.md).

In Azure, the main connections are:

```text
Customer browser -> Customer web -> Mortgage API -> mortgage SQL + document Blob
                         |               |          |
                  customer sessions SQL  -> Products API -> products SQL
                                         -> Eligibility API (no database)
Staff browser -> Staff web -------------> Mortgage API
                     |
                     -> Microsoft Entra ID
Mortgage SQL outbox -> Outbox publisher -> Service Bus queue -> Notifications worker -> notifications SQL
```

For document review, a staff member can request an AI suggestion in Staff Web.
The Mortgage API sends the selected document to Azure Document Intelligence;
staff must check, correct and explicitly verify the result. The classifier is
trained on fictional examples only, is not validated for real documents, and
must not be treated as evidence of authenticity. See the
[Document Intelligence operations page](docs/components/infrastructure/document-intelligence.md)
and [ADR-0019](docs/adr/0019-staff-mediated-document-analysis.md).

Aspire uses a development-only customer credential, local document files and,
by default, a local Service Bus emulator. See the separate local and Azure
diagrams in the [architecture guide](docs/architecture.md).

For SQL-backed submissions, the Mortgage API commits an `ApplicationSubmitted` outbox entry with the application and audit entry. In Azure the API then sends a wake-up to Service Bus; a scale-to-zero publisher drains the SQL outbox into the notifications queue. An independent scheduled job also drains pending rows hourly if a wake-up is lost. The schedule can wake SQL and incur costs; failed jobs, outages or leases can delay recovery beyond an hour. This new Azure recovery path still requires live validation. Aspire runs the publisher's 30-second polling loop locally. The separate Notifications Worker records a simulation by default; optional Resend mode sends a generic demo email only to a configured operator-controlled inbox. Email acceptance is not inbox delivery, and uncertain outcomes require care before replay. See [architecture.md](docs/architecture.md) and the [Azure deployment guide](docs/azure-advanced-deployment.md#optional-resend-demo-email) for setup, cost, security and limitations.

Customers can start an assessment anonymously, then sign in to save their draft to an account before review and submission. The normal sign-in journey saves automatically; it does not submit. They can reopen submitted applications and upload supporting documents afterwards. An unlinked draft depends on the browser session. Submission can be retried with the same account, attempt key and application version; the browser session holds the key for a minimal receipt available for 24 hours. Staff must sign in with Entra and have the `MortgageStaff` role. The API validates both the calling app and the delegated staff identity, scope and role; audit entries use the validated tenant/object IDs. In Azure the customer app uses a managed identity with the API's `MortgageCustomer` application role. Browser-supplied identity or role headers are not accepted as staff identity.

Staff can correct submitted or awaiting-information applications with a reason;
the original values and correction history are retained. Changes to property
or finances require a fresh indicative assessment, product check and staff
confirmation. Customers see the current details and correction notice when
they return; no automatic correction notification is sent. See the
[staff correction workflow](docs/components/apps/staff-web.md#correcting-submitted-details)
and [ADR-0023](docs/adr/0023-submitted-application-corrections.md).

Starting or restarting a customer application requires an anti-forgery-protected POST and is limited to five attempts per observed remote address per ten minutes per web replica. Each web replica also limits dynamic requests to 300 per minute, excluding liveness and readiness probes. Behind a reverse proxy, observed addresses may be shared or untrusted; the replica-wide limit is shared by all visitors and can deny legitimate requests. These in-process limits are basic demo safeguards, not a WAF or distributed abuse-prevention boundary; use a trusted edge rate limiter for production.

In-progress customer and staff drafts expire after 30 days without authorized customer or staff activity; rejected reads do not extend retention, and submitted applications are not expired. Deletion or expiry records an audit event and leaves a minimal tombstone without the application details. While the Mortgage API is running, it retries document cleanup in the background and rechecks tombstones daily to remove any late-arriving uploads; cleanup waits if the API is stopped. Audit events and tombstones are retained; choose an appropriate retention policy before using real data.

An uncertain document upload or database commit retains the uploaded content instead of risking deletion of a committed document. The API logs the application and document IDs for investigation. Orphaned content for active applications is **not automatically reconciled**: inspect these warnings, confirm the final application metadata and wait for any in-flight operations before manually removing unreferenced blobs. Do not rely on this prototype for important documents without durable upload reconciliation and tested Blob recovery.

See the [prototype and proposed production diagrams](docs/architecture.md#azure-deployment) for boundaries, hosting, security and limitations. The production diagram is a target design, not an available deployment.

## Local development with Aspire

### 1. Prepare your computer

1. Install the [.NET 11 SDK](https://dotnet.microsoft.com/download/dotnet/11.0)
   version 11.0.101 or a later patch in the same feature band
   and [Docker Desktop](https://www.docker.com/products/docker-desktop/).
2. Start Docker Desktop and wait until it reports that it is running.
3. Open this repository in VS Code and select **Terminal → New Terminal**.
   Run `dotnet --version` and `docker --version` to check the tools. If a
   command is not found, install or start the relevant tool before continuing.
4. Trust the ASP.NET Core development certificate:

   ```bash
   dotnet dev-certs https --trust
   ```

   Follow the operating system's trust prompt. This allows local HTTPS.
5. Local notification processing starts an emulator and a separate SQL Server
   container. Read the [Service Bus emulator license](https://github.com/Azure/azure-service-bus-emulator-installer/blob/main/EMULATOR_EULA.txt)
   and [SQL Server license](https://go.microsoft.com/fwlink/?LinkId=746388).
   If you accept both, record your acknowledgement on this computer:

   ```bash
   dotnet user-secrets set LocalNotifications:AcceptEmulatorLicense true --project PD.AppHost
   ```

   Run this from the repository root. You should see `Successfully saved`.
   It saves the acknowledgement in your local .NET user-secrets store, not
   in the repository. You do not need to repeat it for each run on this
   computer under the same user account. If you do not accept both licenses, use the
   [opt-out instructions](#local-notification-processing) instead.

### 2. Configure sign-in

Follow [Configure Entra for staff and the API](#configure-entra-for-staff-and-the-api).
This requires an Entra tenant and an administrator who can grant consent.
Without that setup, staff sign-in will not work. To review or submit a
customer application locally, also configure the separate customer tenant
and Customer Web settings described in the
[customer sign-in guide](docs/components/apps/customer-web.md#configure-customer-sign-in).
Without them, customers can start an assessment but cannot sign in or submit.

### 3. Start and check the apps

1. The local SQL volume persists between runs. Starting the default emulator
   processes **all pending local outbox events**, including older submissions.
   Use fictional data; if you do not want those events processed, use the
   [opt-out instructions](#local-notification-processing).
2. In the terminal, ensure the current folder contains
   `PD.Mortgages.slnx`. Then run:

   ```bash
   dotnet run --project PD.AppHost --launch-profile https
   ```

3. Open the Aspire dashboard URL printed in the terminal. It is a local page
   showing the apps, their status and logs. Wait for the resources to start;
   the first run may download images and take longer. Use the dashboard links
   to open the customer and staff apps. Sign in to Staff Web with an assigned account.
4. Try a customer-to-staff journey using **fictional data only**. To stop the
   local apps, return to the terminal and press **Ctrl+C**. Local SQL data is
   kept in a Docker volume, so stopping the apps does not erase it.

Aspire starts both web apps, the internal Mortgage, Products and Eligibility APIs, the Notifications Worker, and a local Service Bus emulator. One SQL Server container has separate `mortgages`, `products`, `customer-sessions` and `notifications` database resources; a second SQL Server container supports the emulator. Aspire generates separate, process-scoped keys for Mortgage's calls to Products and Eligibility; no local service key needs to be configured manually.

Aspire runs the .NET apps locally and the SQL servers and emulator in Docker. For a container image, build from the repository root using the relevant service Dockerfile, for example `docker build -f PD.Mortgages.Customer.Web/Dockerfile .`. Azure deployment uses seven service images, including the event-driven outbox-publisher Container App, and a separate database-bootstrap image.

The Mortgage API stores documents under `LocalApplicationData/PD.Mortgages`; the SQL Docker volume persists data across restarts. The APIs migrate the mortgage and product databases locally at startup, and the customer web app migrates the customer-session database. Aspire creates a fresh, process-scoped development credential for customer-to-API calls; it is accepted **only** by an API running in Development. Staff still need real Entra sign-in and a delegated API token.

Local Aspire and the Azure prototype seed 12 fictional staff applications and,
optionally, 11 belonging to a configured customer test account. The examples
cover saved journey stages, submissions and different document review states.
See the [scenario and setup guide](docs/components/apps/mortgage-api.md#fictional-demo-applications).

**Replacement:** the first startup of this version retires the previous 12
seeded applications, including edits and uploaded documents on those examples.
Audit entries are retained and document removal runs asynchronously. Other
applications are unaffected. New examples are not overwritten on later starts,
and deleted examples are not recreated. Seeding is enabled only by prototype
configuration, not the API defaults. Local SQL and document files persist
independently; deleting a SQL volume does not delete local document files.

### Local notification processing

By default, Aspire starts the emulator and enables the Outbox Publisher
and Notifications Worker in Development. The worker migrates its local
notifications database before starting. The emulator and its SQL dependency
need extra memory and disk space and may need to download container images.
To check the flow:

1. In the Aspire dashboard, wait for the local SQL servers, emulator, API and
   worker to start. Open the customer app from its dashboard link.
2. Complete and submit an application using fictional data. A successful
   submission can appear before its notification is processed.
3. Return to the dashboard, find `notifications-worker` in the resources
   list and open its console logs. Look for `Simulated notification recorded`.
   The local publisher polls roughly every 30 seconds; by default no email is sent.
4. Stop the local apps with **Ctrl+C** in the terminal running Aspire when
   finished.

To start without the emulator for one run, use this Bash or zsh command:

```bash
LocalNotifications__UseEmulator=false dotnet run --project PD.AppHost --launch-profile https
```

In PowerShell, set `$env:LocalNotifications__UseEmulator = 'false'` before
running the normal command, then run `Remove-Item Env:LocalNotifications__UseEmulator`
after stopping. While disabled, SQL-backed submissions still create pending
outbox events; these will be processed when the emulator is enabled again.

The emulator uses a local connection string and is restricted by the apps to
Development and a loopback address. It does not connect to the Azure queue or
verify Azure Entra permissions, networking or scale-to-zero. The emulator
does not retain queued messages across container restarts: a message already
marked published in SQL can be lost if the emulator stops before processing.
It is a development aid, not a durable queue or production-equivalent test.
The emulator's default message lifetime and retry count also differ from the
Azure queue, so test expiry, retries and dead-letter handling in Azure separately.

#### If local notifications do not start

1. If the terminal asks for license acknowledgement, review both licenses
   and follow [Prepare your computer](#1-prepare-your-computer), or use the
   opt-out command above. Do not set the acknowledgement for someone else.
2. If a container fails to start, check Docker Desktop is running. In the
   Aspire dashboard, open the failed resource's logs and check for the first
   error. The emulator and its additional SQL container may need extra memory,
   disk space and time to start.
3. If an application submits but no notification appears, wait at least
   30 seconds, then check both `outbox-publisher` and `notifications-worker`
   logs in the Aspire dashboard. Verify the emulator is running and that the
   opt-out setting is not active. A failed publisher or worker logs an error;
   correct it before retrying with a fictional application.
4. Do not delete the SQL volume to troubleshoot: it contains local application
   and audit data. If asking for help, share only the relevant error message
   after removing secrets and personal data.

### Configure Entra for staff and the API

Use separate development and Azure registrations in one tenant. For the
portal clicks to create the API and staff registrations, scope, roles and
user assignments, follow [steps 2 and 3 of the setup guide](docs/azure-setup-from-scratch.md#2-create-the-mortgage-api-registration).
For local development, also open Staff Web → **Authentication → Add a
platform → Web** and add `https://localhost:7241/signin-oidc`; add
`https://localhost:7241/signout-callback-oidc` as a Web redirect URI. Save.
The quickstart adds separate Azure callback URIs.

For each environment, check the following:

1. Verify the single-tenant **Mortgage API** registration has Application ID URI `api://<mortgage-api-client-id>`, the enabled delegated scope `Mortgage.Staff`, and enabled app roles with values exactly `MortgageStaff` (Users/Groups) and `MortgageCustomer` (Applications). For a new registration, set `api.requestedAccessTokenVersion` to `2` in its manifest; see the setup guide's caution before changing an existing registration. Ensure the corresponding enterprise application exists.
2. Verify the single-tenant **staff web** registration has the local Web redirects, a client secret and an enabled Users/Groups app role with value exactly `MortgageStaff`. The role value, not just its display name, must match.
3. Verify the staff registration has the Mortgage API's delegated `Mortgage.Staff` permission with administrator consent. Assign each staff user or group to `MortgageStaff` on **both** enterprise applications: the staff web role controls sign-in, and the API role appears in its access tokens. If assignment is required, the Azure customer managed identity also needs the API's `MortgageCustomer` role.
4. Configure the staff app and Aspire from the repository root. Replace the
   placeholders, without the brackets, using each registration's **Application
   (client) ID** and your tenant ID. Use the staff secret **value**, not its
   secret ID. Do not commit these values or share them in chat. The secret
   command can be recorded in shell history; use a secure terminal and follow
   your system's secret-handling policy. .NET user secrets are stored outside
   the repository but are **not encrypted**; use separate development
   credentials and secure your local account:

   ```bash
   dotnet user-secrets set "AzureAd:TenantId" "<tenant-id>" --project PD.Mortgages.Staff.Web
   dotnet user-secrets set "AzureAd:ClientId" "<staff-web-client-id>" --project PD.Mortgages.Staff.Web
   dotnet user-secrets set "AzureAd:ClientSecret" "<staff-web-secret-value>" --project PD.Mortgages.Staff.Web
   dotnet user-secrets set "MortgageApi:TenantId" "<tenant-id>" --project PD.AppHost
   dotnet user-secrets set "MortgageApi:ApiClientId" "<mortgage-api-client-id>" --project PD.AppHost
   dotnet user-secrets set "MortgageApi:StaffClientId" "<staff-web-client-id>" --project PD.AppHost
   ```

Use the secret **value**, not its ID. Aspire configures the API and staff scope from these values. The staff portal fails closed without Entra configuration; the Development customer credential cannot authorize staff calls. For separate standalone processes, configure matching `MortgageApi__DevelopmentKey` values of at least 32 characters on the API and customer app, with `ASPNETCORE_ENVIRONMENT=Development`, and configure `MortgageApi__BaseUrl` and `MortgageApi__Scope` on the web app. Never use a development key in Azure.

The API's [HTTP examples](PD.Mortgages.Api/PD.Mortgages.Api.http) illustrate all operations with bearer tokens. Mutations require the latest application version in the `X-Expected-Version` header; stale edits return a conflict rather than overwriting changes. Development OpenAPI is available at `/openapi/v1.json`.

## Tests

1. Open a terminal in the repository root.
2. Run:

   ```bash
   dotnet test --solution PD.Mortgages.slnx
   ```

3. Check the final summary for failures. An actual staff sign-in still needs
   the Entra setup; inspect skipped tests too. Passing tests alone does not
   prove Azure works.

Tests include API authorization, cross-session isolation, submission, staff audit attribution, document validation, draft lifecycle, concurrent edits, and migration shape. Test tokens are signed locally, not issued by Entra; an actual staff login and Azure deployment require the tenant setup above.

The standalone Playwright browser smoke tests are run from **Actions → Browser
journey smoke tests → Run workflow** after the customer and staff apps are
available. Supply each app's HTTPS origin. They check the customer landing page
and both external sign-in redirects without signing in or creating application
data. They require no credentials. These are entry-point checks, not the
authenticated submission/document-review journey; that requires a dedicated
isolated test environment and non-production customer and staff identities.
The main CI workflow compiles this project; the browser smoke workflow runs it
on demand against the supplied environment.
For local runs, restore and build
`tests/PD.Mortgages.E2E.Tests/PD.Mortgages.E2E.Tests.csproj`, install Chromium
with its generated `playwright.ps1 install chromium` script (PowerShell is
required), set `E2E_CUSTOMER_BASE_URL` and `E2E_STAFF_BASE_URL`, then run:

```bash
pwsh tests/PD.Mortgages.E2E.Tests/bin/Debug/net11.0/playwright.ps1 install chromium
export E2E_CUSTOMER_BASE_URL="https://customer.example"
export E2E_STAFF_BASE_URL="https://staff.example"
dotnet test --project tests/PD.Mortgages.E2E.Tests/PD.Mortgages.E2E.Tests.csproj
```

If PowerShell Preview is installed instead, use `pwsh-preview` in place of
`pwsh`.

### Automated customer-to-staff browser journey

GitHub CI runs the customer-to-staff journey in headless Chromium using
isolated loopback-only test hosts and simulated customer and staff identities.
One run uses in-memory storage; another uses a uniquely named database on a
disposable SQL Server and temporary local document storage. Both check that
customer and staff download links return the uploaded fictional PDF unchanged.
The SQL run also checks the submitted application and outbox event in the
database, and verifies that a different simulated customer cannot open the
application or download its document. Another SQL-backed run drops a
successful API response and checks that retrying produces one submitted
application, outbox event and submission audit entry. The tests need no cloud
credentials or test accounts and discard their fictional data when finished.
Another SQL-backed journey corrects submitted financial and contact details,
checks customer visibility, and confirms a fresh staff assessment without
creating another submission or outbox entry.
They do not validate real Entra sign-in, MFA, Azure Blob Storage, or other Azure
services.

To run the same test locally after building the E2E project and installing
Chromium as above:

```bash
E2E_SIMULATED_LOCAL=true dotnet test --project tests/PD.Mortgages.E2E.Tests/PD.Mortgages.E2E.Tests.csproj --filter-method '*SimulatedCustomerSubmitsDocumentAndStaffVerifiesIt'
```

The test hosts use a temporary self-signed certificate for their loopback web
apps; certificate verification is disabled only for those test browsers. The
simulated authentication exists only in the test project, not the deployed apps.
To run the SQL-backed browser journey locally as well, use the disposable
integration-test script described below; it requires Docker and the SQL Server
license. Customer sessions and product data remain simulated in both runs.

### Interactive local customer-to-staff browser journey

This opt-in test creates one fictional application and PDF, submits them,
checks both customer and staff downloads, classifies and verifies the document
as staff, then checks the customer checklist. It requires a graphical desktop
and interactive customer and staff test accounts; no passwords or browser
session state are saved by the test.
It only accepts `https://localhost:7136` and `https://localhost:7241`, and
leaves the test application and its audit history in the persistent local
database for inspection. It does not analyse the document or call an external
credit bureau. Configure local customer identity as described in the
[customer sign-in guide](docs/components/apps/customer-web.md#configure-customer-sign-in),
including the localhost callback, and configure local staff identity and API
permissions as described above. Use dedicated non-production accounts and
registrations. Trust the local .NET development HTTPS certificate, start
Docker, and start Aspire with notifications disabled. Supply
`CustomerIdentity__Enabled=true`, `CustomerIdentity__Instance`,
`CustomerIdentity__TenantId`, `CustomerIdentity__ClientId` and
`CustomerIdentity__ClientSecret` to the Aspire process environment so the
customer app inherits them. Keep the secret out of shell history, source
control, and chat; use your approved local secret-handling method.

```bash
LocalNotifications__UseEmulator=false dotnet run --project PD.AppHost --launch-profile https
```

Wait for both web apps and dependencies to be ready. In another terminal,
build the E2E project and install Chromium as above, then run:

```bash
export E2E_CUSTOMER_BASE_URL="https://localhost:7136"
export E2E_STAFF_BASE_URL="https://localhost:7241"
export E2E_INTERACTIVE_LOCAL=true
dotnet test --project tests/PD.Mortgages.E2E.Tests/PD.Mortgages.E2E.Tests.csproj --filter-class "PD.Mortgages.E2E.Tests.LocalCustomerStaffJourneyTests"
```

Sign in to the customer account when its browser opens the identity provider;
after the upload, sign in to the staff account in the new browser window. Each
sign-in allows up to ten minutes, including MFA. The test prints its reference
and does not delete the application or local SQL volume. With notifications
disabled, the submission creates a pending local outbox event that may be
processed if local notifications are enabled later. Close Aspire with Ctrl+C
when finished. Unset the three `E2E_` variables after use. This interactive test
is skipped by default and is not unattended GitHub CI coverage.

GitHub CI runs SQL integration tests, including submission, notification
storage, recovery, migration and fictional seed tests, and an additional
publisher-to-worker test through the Service Bus emulator. These use a
temporary SQL Server and a dedicated emulator queue, not Azure or real email.
The same job runs the SQL-backed browser journey against that server.
Both container images are pinned by digest. Their published host ports bind
only to the runner's loopback interface, and the containers are removed after
the run; the SQL password is generated for that run.

To run the same checks locally, start Docker and run:

```bash
dotnet build PD.Mortgages.Tests/PD.Mortgages.Tests.csproj --configuration Release
dotnet build tests/PD.Mortgages.E2E.Tests/PD.Mortgages.E2E.Tests.csproj --configuration Release
pwsh tests/PD.Mortgages.E2E.Tests/bin/Release/net11.0/playwright.ps1 install chromium
bash infra/tests/run-sql-integration.sh --with-servicebus --with-browser
```

This accepts the [SQL Server license](https://go.microsoft.com/fwlink/?LinkId=746388)
and [Service Bus emulator license](https://github.com/Azure/azure-service-bus-emulator-installer/blob/main/EMULATOR_EULA.txt).
It creates and removes disposable containers and their dedicated network.
Omit `--with-servicebus` to skip the emulator and accept only the SQL Server
license; omit `--with-browser` to skip the SQL-backed browser journey. The
browser journey only accepts a uniquely named database on IPv4 loopback.

To run the tests against separately configured services instead, SQL tests
require `MORTGAGE_TEST_SQL_CONNECTION` to point to a **disposable** SQL
Server whose login can create and delete databases. The tests create and
delete uniquely named databases; do not point them at Azure or a server with
important data. Never commit the connection string. The emulator test also
requires `MORTGAGE_TEST_SERVICEBUS_CONNECTION`:

1. Set up a **separate, disposable** SQL Server as described above and a
   **dedicated local emulator** with a `test-submission-notifications` queue.
   The queue is not part of the normal Aspire setup. See Microsoft's
   [emulator setup instructions](https://learn.microsoft.com/azure/service-bus-messaging/test-locally-with-service-bus-emulator)
   for creating a configured queue. Do not use the Azure namespace, normal
   local queue or a queue shared with another consumer: the test receives and
   completes messages.
2. In a secure terminal, set `MORTGAGE_TEST_SQL_CONNECTION` to the disposable
   SQL connection string and `MORTGAGE_TEST_SERVICEBUS_CONNECTION` to the
   dedicated emulator's local connection string. Do not commit or share either
   value. The test requires an emulator connection using a loopback address
   and `UseDevelopmentEmulator=true`.
3. From the repository root, run:

   ```bash
   dotnet test --project PD.Mortgages.Tests/PD.Mortgages.Tests.csproj --filter-trait "Category=ServiceBusEmulator" --fail-skips on --zero-tests-policy strict
   ```

4. Check the test summary, stop the dedicated test resources, and remove the
   connection variables from your terminal session. The tests create and delete
   their own temporary databases; they do not clean up your emulator.

## Azure prototype deployment

The [setup-from-scratch guide](docs/azure-setup-from-scratch.md) gives step-by-step Azure, Entra and GitHub setup without secret values. The [prototype lifecycle guide](docs/AZURE_PROTOTYPE_GUIDE.md) covers fresh bootstrap, resource-group recovery/retry, routine creation and deletion; the [advanced deployment guide](docs/azure-advanced-deployment.md) covers the interactive quickstart, costs and troubleshooting. The quickstart provisions one VNet with a delegated Container Apps subnet and a separate private-endpoint subnet; one Container Apps environment; seven Container Apps (including the event-driven outbox publisher); four SQL databases; private SQL and Blob endpoints; a private database-bootstrap job; and a public Service Bus Basic namespace. Both web apps have public HTTPS ingress. The APIs use internal app-level ingress and are reachable only from within the shared environment; the worker, publisher and bootstrap job have no ingress. SQL and Blob public network access is disabled. The Basic registry and Service Bus remain publicly reachable with identity-based access. Staff access still requires Entra authentication and the staff app is not private-network-only. Apps share one environment, so this is a cost- and quota-conscious prototype, not a production security boundary. Use fictional data only. For the gaps and work to assess before a real bank deployment, see the [productionisation roadmap](docs/production-readiness-roadmap.md).

The [GitHub Actions workflow](.github/workflows/ci.yml) tests changes on push; it **does not build images or deploy them**. Choose **Create prototype - cold** or **Create prototype - warm** for initial creation. After checks succeed, run **Deploy prototype changes** to reconcile changes while preserving the chosen mode. Removed managed resources and their child resources, including data, can be deleted. Follow the [beginner's guide](docs/AZURE_PROTOTYPE_GUIDE.md#release-changes-to-an-existing-prototype) for initial clean creation and secret setup; after deleting prototype resources, no additional subnet migration is needed. Earlier creation and reconciliation runs succeeded in Azure; the newer immutable-creation and targeted-build changes and the complete worker and scaling behavior still require live validation.

Application images use the .NET 11.0.1 runtime and SDK 11.0.101 base images.
Changing these files does not update deployed containers: build and release all
seven application images and the database-bootstrap job image, then verify the
deployed revisions. Update these base image versions as security patches become
available.

These are **prototype cost-reduction choices**, not production availability
recommendations. The SQL template requests the free offer with auto-pause on
free-limit exhaustion; once the allowance is used, a database is unavailable
until the next month. The web apps, APIs and queue-driven publisher and worker
are configured to scale to zero; this configuration has not been validated
live. The warm-mode Mortgage API readiness probe queries its repository and
therefore SQL when SQL-backed; liveness does not. Other web readiness checks
do not prove dependencies. An operator with the configured key can request `https://<customer-host>/health/deep` to
check customer sessions, mortgage SQL, Products and Eligibility; this can
wake them and does not check the full notification or sign-in flows. Without
the key, customer dependency checks are disabled. See the [operator instructions](docs/azure-advanced-deployment.md#submission-notifications).
Maintenance,
connections and external traffic can still keep databases or apps active.
Registry, image builds, the Container Apps environment, private endpoints,
logging and other resources may incur charges; an Azure budget is an alert,
not a spending cap. There is no verified whole-environment pause/resume
procedure or guaranteed £20 monthly cost. See the
[productionisation guidance](docs/production-readiness-roadmap.md#productionising-the-prototype-cost-safeguards)
for the trade-offs and suggested changes.

Products API key rotation is not zero-downtime: the services do not accept overlapping keys. Schedule a maintenance window and update the matching secret on both services. The GitHub workflow does not update secrets. If an update fails, restore the same previously working secret to both services; do not roll back only one.

Eligibility API key rotation has the same limitation: coordinate matching secrets between Mortgage and Eligibility during a maintenance window. For standalone local processes, set matching `EligibilityService__ApiKey` values of at least 32 characters on both APIs and set `EligibilityService__BaseUrl` on Mortgage. See the [Eligibility HTTP examples](PD.Eligibility.Api/PD.Eligibility.Api.http).

Deployments are incremental: clearing `alertEmail` later does not remove a previously created alert or action group. Disable or delete those named resources explicitly in Azure if they are no longer wanted.

### Database migrations

Each database has a separate EF Core migration history:

| Database | Migration project | Owned data | Local migration runner |
| --- | --- | --- | --- |
| `mortgages` | [PD.Mortgages.Infrastructure](PD.Mortgages.Infrastructure/Persistence/Migrations) | Applications, tombstones, audit, outbox and historical simulations | Mortgage API |
| `products` | [PD.Products.Infrastructure](PD.Products.Infrastructure/Persistence/Migrations) | Product catalog and seed data | Products API |
| `customer-sessions` | [PD.Mortgages.CustomerSessions](PD.Mortgages.CustomerSessions/Migrations) | Distributed customer session cache | Customer web app |
| `notifications` | [PD.Notifications.Worker](PD.Notifications.Worker/Migrations) | Simulated notification deduplication | Worker when the local emulator is enabled |

The session cache does not exist in the mortgage database. The Azure bootstrap job applies all four migrations with its admin identity during creation, a planned bootstrap, or a separate manual run; runtime identities have only the required data roles. It also copies historical simulation records from the mortgage database idempotently, failing on conflicting event IDs. Migration histories remain independent and are not copied.

The mortgage migration `20261219210427_StaffActorDisplayNames` adds a nullable
audit display-name column; it does not backfill names. Existing records remain
readable after migration. On 19 December 2026, the migration model and generated
SQL were checked and the migrations were applied to a fresh disposable SQL
Server database. The audit-name migration was also applied to the preceding
schema with an existing audit entry, which remained readable. Review the
rollout and rollback plan before deployment; this local test is not a live
Azure migration. Do not use a shared or live server for tests that create and
delete databases.

The original three migration histories were reset for a fresh deployment. Existing
databases with previous histories cannot apply these initial migrations over
their existing tables; the reset itself does not delete or update data.
For **disposable local data only**:

1. Stop Aspire with **Ctrl+C**. If any data must be retained, stop here and
   plan a tested backup and migration instead.
2. In your SQL administration tool, verify that you are connected to the
   local Docker SQL server, not Azure or another shared server.
3. Confirm the three database names: `mortgages`, `products` and
   `customer-sessions`. Dropping them permanently deletes their data, audit
   history and sessions. Do not delete the shared SQL volume or unrelated
   databases.
4. Drop only those three databases, then restart Aspire. The apps recreate
   them and seed products. Anonymous customers cannot recover drafts without
   their original session.

The successful prototype deployment does not validate this reset against
databases with previous migration histories. Do not apply it to an existing
Azure database without a data migration plan.

Future schema changes must use expand-and-contract migrations: first deploy a schema compatible with both the current and new app revisions, then deploy the new code, and remove old columns only after old revisions are retired. The planned release runs bootstrap before apps when bootstrap inputs change or its baseline is unverified; an incompatible migration can break the old revision and make an image rollback unsafe. Review migration and snapshot JSON compatibility before every deployment.

### Restore exercise

Practice with fictional data in a separate resource group before relying on
recovery. Azure SQL point-in-time restore creates a **new** database and may
incur charges.

1. In Azure Portal, select the exercise subscription and resource group, then
   open the `mortgages` SQL database. Check the available restore window and
   expected cost.
2. Choose a UTC recovery time and a unique destination database name. In a
   terminal signed in to the same subscription, replace the placeholders and
   run:

   ```bash
   az sql db restore --resource-group "<exercise-resource-group>" --server "<sql-server>" \
     --name mortgages --dest-name mortgages-restore-exercise --time "<UTC-time>"
   ```

3. Use an authorized SQL client to check the restored migration history,
   application and audit counts, and a fictional submitted application's data.
4. In an isolated environment, run a compatible API revision with appropriate
   identity permissions and verify a staff read. Do not point the running apps
   at the exercise database or overwrite the original.
5. Record the recovery point, elapsed time and results. When finished, verify
   the exercise database name and delete **only** that database.

SQL restore does not restore document blobs or Data Protection keys. Independently plan, configure and test Blob backup/version recovery before storing any important files; this template does not enable a complete Blob recovery solution. Products and customer sessions have independent databases and restore points; restoring one does not make the others transactionally consistent. Lost sessions or keys prevent customers recovering their prior anonymous session. A real recovery requires a coordinated cutover plan and validation, not just this exercise. This procedure has not yet been executed in Azure.
