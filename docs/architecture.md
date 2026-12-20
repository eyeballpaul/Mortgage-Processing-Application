# Architecture

This page explains **what runs where and why**. It is a reference, not a
deployment procedure. For the actual clicks and commands, follow the
[setup-from-scratch guide](azure-setup-from-scratch.md).

For the rationale behind the major choices, trade-offs and alternatives,
see the [Architecture Decision Records](adr/README.md).

For component-level deployment, startup, scaling, authentication,
observability and cost details, see the
[Component Operations Catalog](components/README.md).

## How to read this page

1. Start with **Runtime boundaries** to see how a browser request travels
   through the web apps and APIs.
2. Read **Persistence** to see where data is stored locally and in Azure.
3. Read **Azure deployment** for network boundaries and the create/delete
   lifecycle.
4. Read **Operations and observability** before troubleshooting or enabling
   optional monitoring, which can add costs.

An **API** is a service called by another app. A **managed identity** is an
Azure-provided identity used instead of an application password. A **private
endpoint** gives a service a private network address. An **outbox** is a
database record that lets the API publish a notification later; a **queue**
holds messages until a consumer processes them. A **worker** is a background
program rather than a web page. A **migration** is a versioned database
change. A **replica** is a running copy of an app.

## Project grouping

Open [PD.Mortgages.slnx](../PD.Mortgages.slnx) to browse the projects in
solution folders. These folders are for navigation; the actual project
directories remain at the repository root.

| Solution folder | What it contains |
| --- | --- |
| Mortgages | Mortgage API, outbox publisher, its domain, supporting libraries and the mortgage test project |
| Products | Products API, its supporting libraries and tests |
| Eligibility | Eligibility API and contracts |
| Notifications | Notifications Worker and its persistence library |
| User Interfaces | Customer and staff web apps, and customer-session persistence |
| Shared | `PD.ServiceDefaults` (host cross-cutting defaults) and `PD.Mortgages.Events` (integration event contract and Service Bus client factory) |
| Hosting | Aspire AppHost and the database bootstrap job, which support multiple areas |

The customer web project and directory are
[PD.Mortgages.Customer.Web](../PD.Mortgages.Customer.Web/); the staff project is
[PD.Mortgages.Staff.Web](../PD.Mortgages.Staff.Web/). The customer app's
assembly and source namespace are `PD.Mortgages.Customer.Web`; its request
counter keeps the `mortgage_web_requests_total` name, and its Azure app and
image remain named `mortgages-web`. The mortgage test project also contains some eligibility and
notification tests. Cross-cutting host code (Serilog, OpenTelemetry,
correlation, security headers, CORS, rate limiting, exception handling and the
JSON health writer) lives in the [PD.ServiceDefaults](../PD.ServiceDefaults/)
library; the `SubmissionMessage` contract and Service Bus client factory live
in [PD.Mortgages.Events](../PD.Mortgages.Events/). The notifications
`DbContext` and migrations live in
[PD.Notifications.Persistence](../PD.Notifications.Persistence/) so the
bootstrap job no longer depends on the worker executable. These replaced the
former `PD.Shared` folder of linked source files.

The Aspire host was renamed from `PD.Mortgages.AppHost` to
[PD.AppHost](../PD.AppHost/). Its existing user-secrets ID was retained.
The former `PD.Mortgages.SharedKernel` is now
[PD.Mortgages.Domain.Types](../PD.Mortgages.Domain.Types/), and its enum
namespace changed from `PD.Mortgages.Domain.Enums` to
`PD.Mortgages.Domain.Types.Enums`. Code outside this repository that references
those project names or enum types must update its references and rebuild.
The Mortgage API's separate wire contracts were not renamed.

## Project dependencies

The graph shows all 33 project files in the repository. Solid arrows are
direct `ProjectReference` dependencies, pointing from the referencing project
to its dependency. Dashed arrows show runtime hosting and service calls
configured by [PD.AppHost](../PD.AppHost/); they are not compile-time project
references. The five projects in the final group are outside
[PD.Mortgages.slnx](../PD.Mortgages.slnx).

```mermaid
flowchart LR
  subgraph Eligibility
    EApi["PD.Eligibility.Api"]
    EContracts["PD.Eligibility.Contracts"]
    EApi --> EContracts
  end

  subgraph Products
    PApi["PD.Products.Api"]
    PApp["PD.Products.Application"]
    PContracts["PD.Products.Contracts"]
    PDomain["PD.Products.Domain"]
    PInfra["PD.Products.Infrastructure"]
    PTests["PD.Products.Tests"]

    PApi --> PApp
    PApi --> PContracts
    PApi --> PInfra
    PApp --> PDomain
    PInfra --> PDomain
    PTests --> PApp
    PTests --> PApi
    PTests --> PDomain
    PTests --> PInfra
  end

  subgraph Mortgages
    MAbs["PD.Mortgages.Abstractions"]
    MApi["PD.Mortgages.Api"]
    MApp["PD.Mortgages.Application"]
    MClient["PD.Mortgages.Client"]
    MContracts["PD.Mortgages.Contracts"]
    MDomain["PD.Mortgages.Domain"]
    MTypes["PD.Mortgages.Domain.Types"]
    MInfra["PD.Mortgages.Infrastructure"]
    MOutbox["PD.Mortgages.OutboxPublisher"]
    MTests["PD.Mortgages.Tests"]
    MTransport["PD.Mortgages.Transport"]
    Sessions["PD.Mortgages.CustomerSessions"]
    CustomerWeb["PD.Mortgages.Customer.Web"]
    StaffWeb["PD.Mortgages.Staff.Web"]
    Notifications["PD.Notifications.Worker"]
    Bootstrap["PD.Mortgages.DatabaseBootstrap"]

    MAbs --> MTypes
    MDomain --> MTypes
    MApp --> MAbs
    MApp --> MDomain
    MInfra --> EContracts
    MInfra --> MApp
    MInfra --> MDomain
    MInfra --> PContracts
    MTransport --> MAbs
    MTransport --> MContracts
    MClient --> MAbs
    MClient --> MTransport
    MApi --> MApp
    MApi --> MContracts
    MApi --> MTransport
    MApi --> MInfra
    CustomerWeb --> MAbs
    CustomerWeb --> Sessions
    CustomerWeb --> MClient
    StaffWeb --> MAbs
    StaffWeb --> MClient
    MOutbox --> MInfra
    Bootstrap --> MInfra
    Bootstrap --> Sessions
    Bootstrap --> PInfra
    MTests --> EApi
    MTests --> MApp
    MTests --> MDomain
    MTests --> MInfra
    MTests --> MApi
    MTests --> MOutbox
    MTests --> Notifications
    MTests --> Bootstrap
    MTests --> StaffWeb
    MTests --> CustomerWeb
  end

  subgraph Shared
    Defaults["PD.ServiceDefaults"]
    Events["PD.Mortgages.Events"]
    NPersist["PD.Notifications.Persistence"]
  end

  subgraph Hosting
    AppHost["PD.AppHost"]
  end

  EApi --> Defaults
  PApi --> Defaults
  MApi --> Defaults
  CustomerWeb --> Defaults
  StaffWeb --> Defaults
  MOutbox --> Defaults
  MOutbox --> Events
  Notifications --> Defaults
  Notifications --> Events
  Notifications --> NPersist
  Bootstrap --> NPersist
  MTests --> Events

  subgraph TestsOutsideSolution["Test projects outside PD.Mortgages.slnx"]
    SecurityTests["tests/PD.Security.Tests"]
    SmokeTests["tests/PD.Smoke.Tests"]
    DatabaseTests["tests/PD.Database.Tests"]
    ContractTests["tests/PD.Contract.Tests"]
    E2ETests["tests/PD.Mortgages.E2E.Tests"]
  end

  SecurityTests --> MApi
  E2ETests --> EApi
  E2ETests --> MApi
  E2ETests --> CustomerWeb
  E2ETests --> StaffWeb

  AppHost -. "hosts" .-> Notifications
  AppHost -. "hosts" .-> MOutbox
  AppHost -. "hosts" .-> PApi
  AppHost -. "hosts" .-> EApi
  AppHost -. "hosts" .-> MApi
  AppHost -. "hosts" .-> CustomerWeb
  AppHost -. "hosts" .-> StaffWeb

  MApi -. "calls at runtime" .-> PApi
  MApi -. "calls at runtime" .-> EApi
  CustomerWeb -. "calls at runtime" .-> MApi
  StaffWeb -. "calls at runtime" .-> MApi
```

## Runtime boundaries

### Azure runtime

```mermaid
flowchart LR
    Browser[Customer browser] --> Customer[Customer web]
    StaffBrowser[Staff browser] --> Staff[Staff web]
    Staff <-->|OIDC sign-in| Entra[Microsoft Entra ID]
    Customer <-->|Customer sign-in| CustomerEntra[Separate Entra External ID tenant]
    Customer -->|Managed identity token + session or account actor| API[Internal Mortgage API]
    Staff -->|Delegated staff token| API
    Customer --> Sessions[(sqldb-customer-sessions)]
    API --> Mortgage[(sqldb-mortgages)]
    API -->|Wake-up after commit| Wake[Service Bus wake-up queue]
    Wake -->|Scale from zero| Publisher[Outbox publisher app]
    Schedule[Hourly recovery job] -->|Read and lease| Mortgage
    Schedule -->|Send| Bus
    Publisher -->|Read and lease| Mortgage
    Publisher -->|Send| Bus[Service Bus notifications queue]
    Bus -->|Receive| Worker[Notifications Worker]
    Worker --> Notifications[(sqldb-notifications)]
    Worker -.->|Optional HTTPS| Resend[Resend email API]
    Worker -.->|Optional secret reference| Vault[Azure Key Vault]
    API --> Documents[(Mortgage document storage)]
    Staff -->|Staff-triggered analysis request| API
    API -->|Public HTTPS; managed identity: classify and extract| DocumentAI[Document Intelligence F0]
    DocumentAI -->|System identity reads fictional training set| Training[(Classifier training Blob)]
    API -->|Internal product lookup| Products[Internal Products API]
    API -->|Indicative decision| Eligibility[Internal Eligibility API]
    Products --> ProductDb[(sqldb-products)]
```

The diagram shows the deployed Azure configuration, not the default local
configuration. Service Bus is publicly reachable and uses separate managed
identities for sending and receiving; it is not a private endpoint. The
Mortgage API commits outbox events with application changes, then sends a
wake-up for the event-driven publisher. An independent hourly job also drains
pending rows; failed executions can still require operator recovery.

The Mortgage API is the only runtime owner of mortgage applications, audit history and documents. It hosts `PD.Mortgages.Application` and `PD.Mortgages.Infrastructure`; the web apps use `PD.Mortgages.Client` and shared contracts instead. The customer app owns its separate session database; staff has no database because no staff-owned data requires one. Customer and staff Data Protection keys are stored in separate private Blob containers in Azure and accessed by their respective identities.

Document analysis is staff-initiated through Staff Web and the Mortgage API.
The API sends document bytes to Azure Document Intelligence using its managed
identity; the Document Intelligence system identity reads only the separate
fictional training Blob container. Analysis suggestions and provenance are
stored in the existing mortgage document review snapshot. Staff must check and
verify every result. The training account must never contain customer files.

In Azure, the API checks the customer application's Entra application role and client ID before accepting its server-generated session or validated customer-account actor. It validates a staff token's issuer, audience, calling client ID, delegated `Mortgage.Staff` scope, `MortgageStaff` API role and tenant/object IDs. Its application service enforces ownership, hides customer drafts from staff, attributes audit entries, validates document uploads and retains optimistic concurrency and transactional SQL audit writes. Customer submission is idempotent for the same account, attempt key and expected version. A receipt exposes only the reference and submission time for 24 hours to that account when the session-held submission key is available; other mortgage operations are not automatically retried. A fictional customer-to-staff journey, including automatic draft linking, submission, PNG upload and correction, and a limited two-account isolation check were exercised in Azure on 20 December 2026. Failure recovery was tested in isolated SQL browser tests, not in Azure; see [ADR-0022](adr/0022-customer-account-journey.md) for scope.

### Local Aspire runtime

```mermaid
flowchart LR
    subgraph Docker["One local SQL Server container"]
        Sessions[(customer-sessions SQL)]
        Mortgage[(mortgages SQL)]
        ProductDb[(products SQL)]
        Notifications[(notifications SQL resource)]
    end
    subgraph Emulator["Local Docker emulator and its separate SQL Server"]
        Bus[Service Bus emulator]
    end
    Browser[Customer browser] --> Customer[Customer web]
    StaffBrowser[Staff browser] --> Staff[Staff web]
    Staff <-->|Staff sign-in| Entra[Microsoft Entra ID]
    Customer <-->|When configured| CustomerEntra[Separate Entra External ID tenant]
    Customer -->|Development credential + session or account actor| API[Mortgage API]
    Staff -->|Delegated staff token| API
    Customer --> Sessions
    API --> Mortgage
    API --> Documents[(Local document files)]
    API --> Products[Products API]
    API --> Eligibility[Eligibility API]
    Products --> ProductDb
    Publisher[Continuous Outbox Publisher] -->|Read and lease| Mortgage
    Publisher -->|Publish| Bus
    Bus -->|Receive| Worker[Notifications Worker]
    Worker --> Notifications
```

Aspire runs the .NET apps locally and creates a process-scoped development
credential for customer-to-API calls. That credential is accepted only in
Development; staff still use Entra sign-in. The local SQL container holds
four logically separate database resources. SQL-backed submissions create
outbox records. By default in Development, Aspire starts a Service Bus emulator,
publisher and worker after license acknowledgement; the worker migrates its
notification database. They can be disabled for a run; see
[local notification processing](../README.md#local-notification-processing).
The emulator uses a separate SQL container and does not test Azure identity or
scaling. Its messages are not retained across container restarts.

#### Follow a local submission

1. A customer or staff member submits an application. The Mortgage API saves
   the submission, audit entry and an outbox record together in `mortgages` SQL.
2. The local publisher checks the outbox roughly every 30 seconds and sends
   pending events to the local emulator. This includes older pending events.
3. The worker receives each event and records a simulated notification in
   `notifications` SQL. It then completes the queue message; by default no
   email is sent. A repeated event does not create another record.
4. To see the result, open the Aspire dashboard and inspect the
   `notifications-worker` logs for `Simulated notification recorded`.
   If the emulator is disabled, events remain pending in SQL instead.

The emulator is a local test tool, not a durable queue. It can lose a message
already marked published in SQL if its container stops before processing it.
See the [local guide](../README.md#local-notification-processing) for setup,
opt-out and troubleshooting.

### Application behaviour

The stateless Eligibility API owns the fictional indicative decision rules; product eligibility remains with Products. Only property value, deposit, income and credit-check consent state are sent, using a distinct shared service key. Mortgage owns the saved decision, rule version and audit event, rechecks application version after the call and rejects stale results. A service failure returns an unavailable response, not a declined decision. Existing decisions without a rule version remain readable. No credit bureau is contacted.

Mortgage records the optional credit-check choice and its consent history. Existing snapshots remain readable: historical consent records are retained, and obsolete snapshot fields are ignored and removed when an application is saved. The consent API now accepts only the credit-check choice; coordinate client and API deployments when changing the contract.

Selected product terms are snapshotted with the application and displayed on customer review and the submitted staff view even if the catalog later changes. The Products API's catalog version is a deterministic per-product content fingerprint, not a monotonic catalog-wide revision; the local mock uses its configured version.
The aggregate requires matching saved terms before submission; a legacy draft without a snapshot must have its product selected again. Historical submitted records without a snapshot remain readable but their original terms cannot be reconstructed.

#### Correcting a submitted application

```mermaid
flowchart TD
    Start[Staff opens submitted application] --> Save[Save corrected details and reason]
    Save --> History[Retain before and after values, staff identity and time]
    Save --> Customer[Customer sees current details and correction notice]
    Save --> Financial{Property or finances changed?}
    Financial -->|No| Existing[Existing review state is unchanged]
    Financial -->|Yes| Pending[Financial review required]
    Pending --> Assess[Staff runs indicative assessment and product check]
    Assess --> Confirm[Staff reviews and confirms result]
    Assess -->|Later financial correction before confirmation| Pending
    Confirm --> FollowUp{Product or result requires follow-up?}
    FollowUp -->|Yes| Flag[Flag follow-up for staff and customer]
    FollowUp -->|No| Reviewed[Review confirmed]
    Confirm -->|Later financial correction after confirmation| Pending
```

The original submission decision and product terms remain historical. The
correction does not change consent, account identity or the submission receipt,
and does not emit a second submission event. An unavailable assessment leaves
review pending. Customers are not automatically notified, and follow-up is
handled outside the prototype. See [ADR-0023](adr/0023-submitted-application-corrections.md)
and the [staff workflow](components/apps/staff-web.md#correcting-submitted-details).

Deleted and expired drafts leave a minimal tombstone and audit history. SQL marks the draft deleted and records the audit event in one version-checked transaction. API-hosted maintenance retries document deletion and periodically rechecks tombstones for uploads that finished after deletion; it also expires in-progress drafts after 30 days without a save; reading an application never writes to the database. Submitted applications are excluded.

Customer and staff screens show the same stable application reference, derived
from the complete application GUID. Staff can search by that reference or the
full GUID and use either to look up retained audit history, including deleted
staff-created drafts. The reference identifies the application but does not
grant access; API route IDs remain GUIDs. Upload content is retained when the
storage or SQL outcome is ambiguous; only known pre-commit failures and
concurrency conflicts are compensated immediately. There is no durable orphan
reconciliation for active applications; operators must investigate the logged
IDs as described in the README.

For both submission paths, the aggregate raises an `ApplicationSubmitted` domain event and SQL saves the status change, pending audit entries and one `MortgageOutbox` row (event type and serialised message) in the same transaction. Concurrency is checked against the version the aggregate was loaded with, so a use case may apply several domain changes before one save. In Azure the API then sends a best-effort wake-up message; the publisher scales from zero, leases and drains pending rows in batches, sends notifications and completes the wake-up. SQL and the wake-up send are not atomic. A separate scheduled job runs the same publisher hourly to recover pending rows, including expired leases; failures and outages can delay recovery and require operator intervention. The job and its Azure execution require live validation. Locally the publisher polls every 30 seconds. A crash after sending but before recording publication can cause a duplicate. By default the worker records one `SimulatedNotifications` row per event and sends no email. Optional Resend mode records separate email state and sends a generic message to an operator-controlled inbox. It uses a durable lease, daily attempt counter and provider idempotency key; acceptance is not delivery and replay after an uncertain outcome can duplicate a message. Invalid messages and explicit delivery failures are dead-lettered. This is at-least-once processing, not exactly-once email delivery. Existing submissions are not backfilled. The in-memory provider does not create outbox events; notifications require SQL. The former file-based application repository has been removed; `Persistence:Provider` is `SqlServer` or `InMemory`, while `DocumentStorage:Provider` still supports `File` for local document bytes.

Mortgage API request and response shapes and their enums live in `PD.Mortgages.Contracts`, which does not reference the domain. The API and typed client use `PD.Mortgages.Transport` to map wire contracts to the models and service interface in `PD.Mortgages.Abstractions`. Namespaces now match their assemblies: `PD.Mortgages.Abstractions.*`, `PD.Mortgages.Transport` and `PD.Mortgages.Application.*`. The application service implements that interface; neither web app nor the client references the application or domain implementation projects. The small `PD.Mortgages.Domain.Types` contains mortgage value enums, their display names and the shared application-reference formatter, but no entities, persistence or business services. They are shared between layers of the mortgage area, not a shared kernel between separate business contexts.

Products and Eligibility requests share a ten-second request budget with an eight-second attempt timeout; Products reads are retried twice within the budget, Eligibility POSTs are never retried. The web apps' Mortgage API clients use per-client budgets (30 s, 90 s for health, 150 s for document analysis) and retry safe methods only. All use `Microsoft.Extensions.Http.Resilience` standard pipelines: service timeouts and transient failures count towards each client's circuit breaker, caller cancellation does not, and the default HTTP client URL logging is disabled. See [ADR-0024](adr/0024-internal-service-authentication.md).

Document analysis polls Azure operations up to 30 times at two-second
intervals; its API HTTP client timeout is 75 seconds. The API attempts to
delete each operation result after polling, but does not guarantee deletion.

## Persistence

| Runtime | Mortgage and audit | Documents | Product catalog | Customer sessions | Notifications |
| --- | --- | --- | --- | --- | --- |
| Aspire | `mortgages` SQL | Local files under `LocalApplicationData/PD.Mortgages` | `products` SQL | `customer-sessions` SQL | Separate `notifications` SQL; processed by default in Development |
| Standalone API | In-memory by default in Development | In memory with in-memory persistence | Mock catalog by default | Owned by customer app | Disabled by default |
| Azure | `sqldb-mortgages` | Private Blob container | `sqldb-products` | `sqldb-customer-sessions` | Separate `sqldb-notifications` |

Aspire uses one local SQL Server container and volume for the application databases; they are logically separate. The emulator has a second SQL Server container for its own use. Azure uses four separate serverless databases on one logical SQL server. Each database has its own migration history, and the session cache is created only in the customer-session database. Existing databases with previous migration histories require the data-safe or disposable-local reset procedure in the [migration guidance](../README.md#database-migrations).

In Aspire, the Mortgage API, Products API and customer web app apply their own databases' migrations at startup. The worker applies the notifications database migrations when the local emulator is enabled. The Azure bootstrap applies all four during creation, when planned before app releases, or when explicitly run, and copies historical mortgage simulation records idempotently; it does not grant schema-migration permissions to the runtime identities.

## Azure deployment

The diagram below is the **current prototype deployment**. The
[production target](#proposed-production-deployment) is a design to assess,
not a second deployment currently implemented by this repository.
The production target does not show a document-analysis provider: the
prototype integration is not approved for production or real customer data.

| Area | Prototype | Proposed production target |
| --- | --- | --- |
| Customer edge | Direct public Container Apps HTTPS; no WAF | Front Door Premium, managed WAF and private origin |
| Public names | Optional Cloudflare DNS records and managed certificates; generated hostnames remain | Governed DNS, certificates, edge and origin access |
| Staff | Public HTTPS and Entra role checks | Approved private workforce access, MFA and Conditional Access |
| App isolation | One shared Container Apps environment | Boundaries and segmentation chosen from a threat model |
| Data and messaging | Private SQL/Blob; public identity-protected Basic Service Bus and registry | Private service access, monitored egress and approved tiers |
| Document analysis | Staff-triggered Document Intelligence F0; fictional classifier data only | Approve data processing, retention, model quality, service tier, regional access and operational ownership before real-data use |
| Availability | Zero minimum replicas and SQL free-limit pause | Warm capacity and recovery selected from agreed objectives |
| Delivery | On-demand create/delete of fictional data | Isolated, controlled releases and protected recovery |

### Network and hosting

```mermaid
flowchart LR
    CustomerBrowser[Customer browser] -->|Public HTTPS| Customer
    StaffBrowser[Staff browser] -->|Public HTTPS| Staff
    Registrar[Domain registrar] -.->|Parent nameservers| PublicDns[Cloudflare public DNS]
    PublicDns -.->|Optional DNS-only CNAME| Customer
    PublicDns -.->|Optional DNS-only CNAME| Staff
    Staff <-->|Staff sign-in| Entra[Microsoft Entra ID]

    subgraph Group["Dedicated prototype resource group"]
        subgraph VNet["VNet 10.42.0.0/16"]
            subgraph AppSubnet["Container Apps subnet 10.42.0.0/24"]
                subgraph AppEnvironment["Shared Container Apps environment"]
                    Customer[Customer web: public ingress]
                    Staff[Staff web: public ingress]
                    API[Mortgage API: internal ingress]
                    Products[Products API: internal ingress]
                    Eligibility[Eligibility API: internal ingress]
                    Publisher[Outbox Publisher app: no ingress]
                    Recovery[Hourly outbox recovery job]
                    Worker[Notifications Worker: no ingress]
                    Bootstrap[Database bootstrap job: no ingress]
                end
            end
            subgraph EndpointSubnet["Private-endpoint subnet 10.42.1.0/24"]
                SqlEndpoint[SQL private endpoint]
                BlobEndpoint[Blob private endpoint]
            end
        end
        Dns[Private DNS zones linked to VNet]
        Sql[(Azure SQL server: four databases)]
        Blob[(Storage account: three Blob containers)]
        Registry[Container Registry: public endpoint]
        Bus[Service Bus Basic: public endpoint]
        DocumentAI[Document Intelligence F0: public service endpoint]
        TrainingStorage[Separate fictional classifier-training Blob account]
        Logs[Log Analytics workspace]
        Vault[Optional Key Vault: public endpoint]
    end
    Resend[Optional external Resend API]

    Customer -->|Internal HTTPS| API
    Staff -->|Internal HTTPS| API
    API --> Products
    API --> Eligibility
    Customer -->|Sessions| SqlEndpoint
    API -->|Mortgage data| SqlEndpoint
    Publisher -->|Lease outbox rows| SqlEndpoint
    Recovery -->|Lease outbox rows| SqlEndpoint
    Products -->|Product data| SqlEndpoint
    Worker -->|Notification records| SqlEndpoint
    Bootstrap -->|Users and migrations| SqlEndpoint
    SqlEndpoint --> Sql
    API -->|Documents| BlobEndpoint
    API -->|Staff-triggered public HTTPS; managed identity| DocumentAI
    DocumentAI -->|System identity: Blob Data Reader| TrainingStorage
    Customer -->|Data Protection keys| BlobEndpoint
    Staff -->|Data Protection keys| BlobEndpoint
    BlobEndpoint --> Blob
    Dns -.->|Private name resolution| SqlEndpoint
    Dns -.->|Private name resolution| BlobEndpoint
    API -->|Send wake-up| Bus
    Bus -->|Wake-up receiver and scaler| Publisher
    Publisher -->|Send notification| Bus
    Recovery -->|Send notification| Bus
    Bus -->|Receiver identity| Worker
    Worker -.->|HTTPS when enabled| Resend
    Worker -.->|Managed identity secret reference| Vault
    Registry -.->|Images pulled with identity| AppEnvironment
    AppEnvironment -.->|Console logs| Logs
```

The optional Key Vault is separately provisioned and retained across normal
prototype delete/create runs; its endpoint is public and
access is controlled by Azure RBAC, not a private endpoint. The worker's Resend
HTTPS traffic leaves Azure through normal outbound internet access; there is no
dedicated egress firewall. See [Resend setup](azure-advanced-deployment.md#optional-resend-demo-email).
The optional public names are managed in Cloudflare, separate from private DNS.
The Cloudflare setup check passed live on 2026-12-16; record creation and
certificate binding have not been verified live. See the
[public DNS runbook](components/infrastructure/public-dns.md).
The arrows show logical connections, not every DNS query or network hop. The
customer and staff web apps have public HTTPS ingress in the shared environment.
The APIs use internal app-level ingress, so they can be reached by apps in that
environment but not directly from the internet. The environment has a public
load balancer for the web apps; that does not make internal-ingress APIs public.
SQL and Blob are Azure services outside the VNet, accessed through the private
endpoints inside it; their public network access is disabled. The registry and
Service Bus namespace are public endpoints, with identity-based access. The
queue is part of the Service Bus namespace.

Document Intelligence is a separate F0 Cognitive Services account with local
authentication disabled. Mortgage API and deployment identities receive
Cognitive Services User on that account. The AI system identity receives
Blob Data Reader on the separate training container; the deployment identity
uploads generated fictional samples using Blob Data Contributor. The training
storage account has public HTTPS networking but anonymous access and shared-key
authentication disabled. Document Intelligence accesses the Blob endpoint
using its system identity. Customer documents remain in the private document
storage account and are sent to Document Intelligence only when staff requests
analysis. The service endpoint is public HTTPS; no private endpoint or
dedicated egress firewall is configured for it.

The Eligibility API has no database and shares a separate secret with Mortgage API. The customer managed identity can access only its session database and customer key container, and is assigned the API application role. The Mortgage API identity can access the mortgage database and document container; the Products API identity has read access to its catalog database. The publisher identity has table-scoped `SELECT` and `UPDATE` on `dbo.MortgageOutbox` only. The staff identity accesses its own key container and has no SQL or document access. Staff API authorization uses delegated tokens, not the staff app's managed identity. The quickstart assigns the customer API role; the bootstrap job's managed identity provisions SQL users and applies migrations.

One VNet (`10.42.0.0/16`) contains a Container Apps subnet (`10.42.0.0/24`)
and a private-endpoint subnet (`10.42.1.0/24`). The shared Container Apps
environment uses the delegated Container Apps subnet. SQL and Blob private
endpoints use linked private DNS zones; public network access is disabled for
both services. The Basic registry and Basic Service Bus namespace remain
publicly reachable with identity-based access; Basic is retained for prototype
cost, not private networking. The API can send to the wake-up queue; the publisher
can receive from it and send to the notification queue. The worker has
queue-scoped receiver access and its own SQL identity. A separate
scaler identity has namespace-scoped Service Bus Data Owner, as in Microsoft's
KEDA example, and is unavailable to application containers (`lifecycle: None`).
This is broader than receiver access. Local Service Bus authentication is
disabled. The worker and publisher have no ingress and are configured for zero
to one replicas; scale-from-zero and permissions still need live validation.
Only the two web apps have public application
ingress; the registry and Service Bus are separate public Azure service endpoints.

This is not a production security boundary: staff ingress is public, and the
Basic registry and Service Bus endpoints are public. The prototype needs
further security, privacy, backup and retention review before handling real
data. The in-memory staff token cache is lost on restart; staff may be prompted
to sign in again. A customer-to-staff journey and simulated notification were
observed using the earlier API-hosted consumer; the event-driven publisher app,
separate worker and scale rule have not yet been tested live. See the
[prototype lifecycle guide](AZURE_PROTOTYPE_GUIDE.md) for create/delete and
identity setup, and the [advanced deployment guide](azure-advanced-deployment.md)
for cost notes and operational details.

### Proposed production deployment

This is a target for assessment, **not an implemented or approved deployment**.
The bank must select regions, environments, segmentation, capacity and
resilience against its own threat model and service objectives.

```mermaid
flowchart LR
    Browser[Customer browser] -->|HTTPS| Edge[Front Door Premium and managed WAF]
    StaffUser[Staff on managed device] -->|MFA and approved private access| Staff[Staff web]
    StaffUser <-->|Workforce authentication| Entra[Microsoft Entra ID]
    Edge -->|Private Link| Web[Customer web]

    subgraph LandingZone["Production landing zone: private application and data networks"]
        Web --> API[Mortgage API]
        Staff --> API
        API --> Products[Products API]
        API --> Eligibility[Eligibility API]
        API --> Sql[(Private SQL)]
        Products --> Sql
        Web --> Sql
        API --> Blob[(Private Blob)]
        Web --> Blob
        Staff --> Blob
        API --> Bus[Private Service Bus]
        Bus --> Publisher[Outbox publisher and recovery]
        Publisher --> Sql
        Publisher --> Bus
        Bus --> Worker[Notification worker]
        Worker --> Sql
        Registry[Private container registry] -.-> Web
        Registry -.-> API
        Registry -.-> Worker
        Firewall[Controlled egress and firewall policy]
        Dns[Private DNS]
    end
    Monitor[Central security monitoring and SIEM] -.-> Edge
    Monitor -.-> LandingZone
    Backups[Protected backups and tested recovery] -.-> Sql
    Backups -.-> Blob
    Pipeline[Approved deployment pipeline via private access] -.-> Registry
```

Arrows are logical flows, not a complete network or queue topology. The
customer origin must not be publicly reachable around the WAF. Staff access,
egress routing, environment boundaries and private DNS must be designed and
tested; the diagram does not imply these controls exist today. Private
Service Bus requires an appropriate tier. Capacity, private connectivity,
monitoring and recovery add ongoing costs. See the
[productionisation roadmap](production-readiness-roadmap.md) for identity,
application, operational and assurance work.

### Creation, updates and deletion

```mermaid
flowchart TD
    Fresh[Local: fresh bootstrap] --> EntraGitHub[Create Entra apps and GitHub OIDC]
    EntraGitHub --> Script[Configured quickstart]
    Recovery[Local: resource-group recovery or Azure retry] --> Script
    Create[GitHub: Create prototype - cold or warm] -->|OIDC; retained group and identities required| Script
    Script --> Foundation[Bicep: network, apps environment, SQL, customer Blob, AI account and fictional training Blob]
    Foundation --> TrainingChoice{"GitHub create or reconcile?"}
    TrainingChoice -->|Yes| Classifier[Train or validate fictional classifier]
    TrainingChoice -->|No: interactive quickstart| Images[Build eight images in Container Registry]
    Classifier --> Images
    Images --> Bootstrap[Run no-ingress bootstrap job in shared environment]
    Bootstrap --> Apps[Deploy public web ingress and internal API ingress]
    Apps --> Callbacks[Update Staff Web callbacks in Entra]
    Callbacks --> Ready[Check public readiness]
    Ready --> Finalize[Local finalizer: scoped permissions and deployment stacks]
    Finalize --> Owners[Foundation and per-app deployment stacks owned]

    Push[Push to main] --> CI[Build, test and security checks]
    CI --> Deploy[Manual: Deploy prototype changes]
    Owners --> Deploy
    Deploy --> Shared[Reconcile foundation stack]
    Shared --> ClassifierCheck[Train or validate fictional classifier]
    ClassifierCheck --> Builds[Plan and build affected images]
    Builds --> Migrate[Run bootstrap if required]
    Migrate --> Update[Reconcile app stacks and release changed images]
    Update --> Removed[Delete removed managed app stacks]

    Delete[GitHub: Delete prototype resources] --> Review[Check known resources and staff callbacks]
    Review -->|Recognized| Remove[Delete prototype resources and data]
    Review -->|Unknown top-level resources or invalid DNS links| Stop[Stop; inspect remaining costs]
    Remove --> Retain[Keep group, identities, group permissions and Document Intelligence classifier]
```

Fresh bootstrap creates Entra and GitHub configuration, then calls the same
configured quickstart and finalizer used by resource-group recovery. Both
local paths pass values through a mode-0600 temporary JSON file so secrets
are not simulated as terminal input or included in command arguments. The
finalizer restores group-scoped permissions for newly created identities,
extends the notification permission condition, and initializes deployment
stack ownership. Resource-group recovery can also reconcile an existing
dedicated group after an Azure deployment or finalization failure.

GitHub creation builds all eight images with commit tags and deploys their
digests; after adoption it verifies the images, active revisions and successful
bootstrap before recording image baselines. It does not infer a foundation
migration baseline from creation, so the first reconciliation can rerun
bootstrap. Local interactive creation retains the conservative `latest` path.
Deletion still removes the container registry and its stored images.

The on-demand create workflow uses the same quickstart script, but does not
create a missing group, identities or customer app-role assignment. Entra
registrations and GitHub configuration are outside the group and remain after
normal deletion. Fresh bootstrap does not resume incomplete Entra or GitHub
identity setup; inspect partial state before retrying. Once repository
settings and secrets are saved, use recovery to retry the Azure phase rather
than rerunning bootstrap. The delete workflow
removes the current staff callback URIs before deleting recognized resources;
an error after deletion starts can leave a partially deleted, billable
environment. It permanently deletes databases, blobs, queue data, images and
logs. There is no verified whole-environment pause.

The current topology is intended for a clean creation. After **Delete
prototype resources**, run the chosen cold or warm creation action directly; no separate subnet
migration or additional delete-and-recreate step is needed. Deletion
permanently removes SQL, customer and training Blob data, queue, image and log data while retaining the
resource group and managed identities. These deployment scripts do not move
live Container Apps between environments, so do not use a clean-create workflow
to preserve an older single-environment deployment.

Push checks do not build images or deploy. The manual workflow verifies a
successful current-main push build, reconciles the shared stack, builds needed
images, runs the bootstrap when needed, and reconciles app stacks in dependency
order. It compares deployed commit and digest markers; unknown baselines are
rebuilt. Removed stack-managed resources and their child resources and data can
be deleted. Shared foundation resources are deployed as a group when the
foundation changes. Separate older workflows remain available for individual
releases, bootstrap and create-only infrastructure previews.
Image builds and GitHub lifecycle, release and infrastructure workflows share a
concurrency group, but manual quickstart runs do not. For the required setup
and step-by-step operation, see the
[prototype lifecycle guide](AZURE_PROTOTYPE_GUIDE.md).

## Operations and observability

The five web/API apps log request route, status, duration and W3C trace/span IDs; HTTP clients propagate the trace context between services. The worker logs processing and failures separately. The existing Log Analytics workspace retains logs for 30 days and is charged by ingestion. Avoid logging request bodies, tokens or personal data. Correlate a journey by searching `ContainerAppConsoleLogs_CL` for its trace ID. Request counters are emitted as .NET meters, but this deployment does not configure a metrics exporter.

An optional `otlpEndpoint` enables OpenTelemetry HTTP server and client span export to a trusted, separately provisioned OTLP collector; it is off by default. The endpoint must use HTTPS outside Development and cannot contain credentials. Set `otlpProtocol` to `grpc` (the default) or `http/protobuf` to match the collector. Root traces are sampled at 10%, with downstream services honoring the parent decision. URL path and query tags are removed before export, but telemetry can still contain operational metadata: assess the destination, security and retention before enabling it. An Azure Monitor connection string is not an OTLP collector endpoint. Collector and ingestion costs are additional; test connectivity and data handling before relying on traces.

These checks and scaling settings are deliberate prototype cost safeguards,
not a production availability design. In warm mode, Bicep configures
readiness every 10 seconds and liveness every 30 seconds for the five HTTP apps.
Mortgage API readiness checks its repository, including SQL when SQL-backed;
its liveness and the other HTTP apps' readiness do not check SQL. Cold mode does
not explicitly configure these probes; Azure platform defaults may still apply.
Customer web bypasses session middleware for health endpoints.
The customer `/health/deep` endpoint requires an operator key and manually checks its
session store and the Mortgage API's mortgage SQL, Products and Eligibility.
It can wake apps and databases. It does not check Blob storage, notification
processing or staff sign-in; retry after cold starts. Staff `/health/deep`
requires staff authentication. Customer `/health/dependencies` also requires
the key and retains its Products and Eligibility checks. Without a configured
key, both customer dependency checks return 503 and log a startup warning;
the platform probes remain available.

Each web replica allows 300 dynamic requests per minute, shared among visitors,
and excludes the lightweight platform probe paths. Static files served before
the limiter are not covered. The separate customer start and dependency limits
remain per observed address and per replica. These are not a distributed edge
limiter or a WAF, and shared limits can affect legitimate visitors.

Both app release paths wait for the intended sole active revision and check
public readiness for selected web apps. They do not test internal APIs, the
worker, or `/health/dependencies`.
The interactive quickstart and on-demand creation check public readiness.
None of these checks exercise staff sign-in or complete business flows.

Maintenance and open connections may keep SQL active while apps run. The template requests serverless SQL and the free offer; it does not explicitly set an idle auto-pause interval. Check the actual deployed settings. Auto-pause on allowance exhaustion makes the database unavailable until the next month. Setting `alertEmail` provisions an optional paid five-minute Azure Monitor log alert for repeated 5xx responses and an email action group; it is disabled by default. The alert depends on console-log ingestion and does not detect a complete logging outage. Verify delivery in Azure and add an independent availability/replica alert before relying on the demo. Review ingestion, alert frequency and retention costs. Follow the [restore exercise](BACKUP_AND_DISASTER_RECOVERY.md#isolated-sql-restore-exercise) and migration guidance before deploying future schema changes.

See the [productionisation roadmap](production-readiness-roadmap.md#productionising-the-prototype-cost-safeguards)
for health, scaling, SQL and delivery changes to assess against production
service objectives.
