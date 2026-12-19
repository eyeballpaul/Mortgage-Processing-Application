# Azure deployment configuration

The [prototype lifecycle guide](../docs/AZURE_PROTOTYPE_GUIDE.md) covers routine
use; the [advanced deployment guide](../docs/azure-advanced-deployment.md)
covers the quickstart. This page summarizes their configuration values.

## How to use this page

1. Follow the [first-time setup guide](../docs/azure-setup-from-scratch.md) if
   you have not deployed before.
2. Before running the quickstart, use the first table below to gather its
   inputs. Keep secrets in a password manager, not in this file.
3. Before running an on-demand workflow, add the GitHub values in the second
   table and complete the linked permission checks. A variable is an
   identifier; a secret is a credential whose value must not be shared.
4. On retries, use the same resource names and matching secret values unless
   you have deliberately planned a change.

For the on-demand GitHub create and delete workflows, including the additional
repository variables, secrets, retained identities and required permissions,
see [on-demand setup](../docs/azure-on-demand-setup.md).

## Interactive quickstart

The quickstart reads the current subscription and signed-in Entra user, and
creates a missing resource group after confirmation. It prompts for:

| Value | What to enter and where to find it |
| --- | --- |
| Resource group and region | Existing or new group name; the script asks for a region only for a new group |
| Container registry | Globally unique registry name; find an existing name in the resource group and reuse it when retrying |
| SQL server | Globally unique logical server name; find an existing name in the resource group and reuse it when retrying |
| Storage account | Globally unique lowercase storage account name; find an existing name in the resource group and reuse it when retrying |
| Mortgage API client ID | Entra → App registrations → Mortgage API → Overview → Application (client) ID |
| Staff web client ID | Entra → App registrations → Staff Web → Overview → Application (client) ID |
| Staff web client secret | Secret **value** saved when created under Staff Web → Certificates & secrets; not its secret ID |
| Products and Eligibility keys | Two different 32–128 character keys using letters, digits, underscores or hyphens; retain existing keys for retries |
| GitHub setup and repository | Optional automatic setup for an existing deployment app and `owner/name` repository; answer `n` if prerequisites are missing |

Generate each API key with `openssl rand -hex 32` and retain it securely for
retries. Do not commit credentials or paste them into logs or chat. The
quickstart creates a restricted temporary parameters file and removes it on
normal exit; it does not persist the credentials for you.
Automatic GitHub setup requires `gh`, authentication and repository variable
management access, plus existing `AZURE_CLIENT_ID` and `AZURE_TENANT_ID`
repository variables and the deployment app's federated credential.
The quickstart grants Azure roles, updates the subscription, group and registry
repository variables, and adds staff callbacks to Entra. Its optional
queue-scoped condition covers the publisher sender and worker receiver on the
notification queue, but not the wake-up queue or namespace-scoped scaler
assignments; complete the
[group-scoped setup and notification extension](../docs/azure-on-demand-setup.md#2-allow-the-deployment-identity-to-manage-azure-resources).
Choose manual GitHub setup on first-time deployment if those prerequisites do
not yet exist.

It uses the shared `cae-pd-mortgage-prototype` Container Apps environment for web apps,
APIs, workers and the bootstrap job. It deploys
seven apps: `ca-pd-mortgage-customer-web`, `ca-pd-mortgage-staff-web`,
`ca-pd-mortgage-api`, `ca-pd-mortgage-products-api`,
`ca-pd-mortgage-eligibility-api`, `ca-pd-mortgage-notifications` and
`ca-pd-mortgage-outbox-publisher`. It also deploys the manual
`job-pd-mortgage-db-bootstrap` job. Logical service and image names remain unchanged.

Global registry, SQL server, document storage, training storage and Service Bus
names use a shared four-digit suffix. Save their complete names as repository
variables and reuse them on retries; availability checks do not reserve names.
Storage and registry names cannot contain hyphens. The resource group, managed
identities, Document Intelligence account and configured vault retain their
existing names. Managed certificates use a readable prefix plus a longer random
suffix to avoid overwriting a competing certificate.

## GitHub Actions variables

1. In GitHub, open the repository → **Settings → Secrets and variables →
   Actions → Variables**.
2. Select **New repository variable**, add the required values and any
   optional values you use, then select **Add variable**. Update existing
   entries rather than duplicating them. They are identifiers, not credentials.
3. The first five are also used by image builds and the manual release and
   infrastructure workflows.
   The on-demand workflows also require the remaining non-optional values.

| Variable | Where to find its value |
| --- | --- |
| `AZURE_CLIENT_ID` | GitHub deployment app registration → Application (client) ID |
| `AZURE_TENANT_ID` | That registration → Directory (tenant) ID |
| `AZURE_SUBSCRIPTION_ID` | Azure Portal → Subscriptions → selected subscription → Subscription ID |
| `AZURE_RESOURCE_GROUP` | Dedicated prototype resource group name |
| `AZURE_CONTAINER_REGISTRY` | Registry **name**, not its login server URL |
| `AZURE_SQL_SERVER` | Prototype SQL server name |
| `AZURE_STORAGE_ACCOUNT` | Prototype storage account name |
| `AZURE_DOCUMENT_INTELLIGENCE_ACCOUNT` | Explicit retained Document Intelligence account name |
| `AZURE_TRAINING_STORAGE_ACCOUNT` | Separate classifier training storage account name |
| `AZURE_SERVICE_BUS_NAMESPACE` | Prototype Service Bus namespace name |
| `AZURE_RESOURCE_NAMING_VERSION` | Set to `2` only after all resource names are configured |
| `MORTGAGE_API_CLIENT_ID` | Mortgage API app registration → Application (client) ID |
| `STAFF_CLIENT_ID` | Staff Web app registration → Application (client) ID |
| `CUSTOMER_IDENTITY_TENANT_ID` | Optional as a group: customer external tenant → Directory (tenant) ID |
| `PROTOTYPE_DEMO_CUSTOMER_OBJECT_ID` | Optional: customer external tenant → Users → selected test user → Object ID (not the app client ID) |
| `CUSTOMER_IDENTITY_CLIENT_ID` | Optional as a group: Customer Web registration → Application (client) ID |
| `CUSTOMER_IDENTITY_INSTANCE` | Optional as a group: external tenant authority, for example `https://your-subdomain.ciamlogin.com/` |
| `PROTOTYPE_DNS_ZONE` | Optional lowercase prototype subdomain for custom hostnames |
| `CLOUDFLARE_ZONE_ID` | Parent Cloudflare zone ID; required when custom hostnames are configured |
| `AZURE_ALERT_EMAIL` | Optional alert recipient; enables a paid Azure Monitor alert |
| `OTLP_ENDPOINT` | Optional trusted OTLP collector endpoint |
| `OTLP_PROTOCOL` | Optional `grpc` (default) or `http/protobuf` |
| `NOTIFICATIONS_MODE` | Optional `simulation` (default) or `resend` |
| `RESEND_VAULT_NAME` | Optional dedicated Key Vault name; required to retain it during guarded deletion |
| `RESEND_FROM` | Single verified Resend sender address |
| `RESEND_DAILY_LIMIT` | Optional provider-request attempt limit, 1–100 per UTC day; default 10 |

4. Select **Secrets → New repository secret** and add `STAFF_CLIENT_SECRET`,
   `PRODUCTS_API_KEY`, `ELIGIBILITY_API_KEY` and `DEPLOYMENT_FINGERPRINT_KEY`.
   Generate the last with `openssl rand -hex 32` and keep it stable. Use
   the same staff secret value and matching service keys as the deployment.
   GitHub will not show their values after saving them. Never put them in
   variables, Git or chat.
   To enable customer sign-in and submission, also add
   `CUSTOMER_IDENTITY_CLIENT_SECRET` and all three customer identity variables
   above. Supply all four settings or none. Without them the initial
   assessment remains available, but sign-in and submission are unavailable.
   See the [customer sign-in guide](../docs/components/apps/customer-web.md#configure-customer-sign-in).
   To seed customer-owned examples, also set `PROTOTYPE_DEMO_CUSTOMER_OBJECT_ID`
   for a test user in that tenant. Review the
   [replacement and account-change precautions](../docs/components/apps/mortgage-api.md#fictional-demo-applications)
   before deploying.
   Optionally add a separate `OPERATOR_HEALTH_KEY`, generated with
   `openssl rand -hex 32`, to enable customer deep and dependency checks.
   Without it those checks are disabled. It is also stored as a secret in
   Staff Web for the admin customer health check; rotate and deploy both web
   apps together. Keep a copy in a password manager;
   see the [operator instructions](../docs/azure-advanced-deployment.md#submission-notifications).
   When enabling Resend, also add `RESEND_RECIPIENT` as a secret containing
   the single controlled demo inbox. The Resend API key belongs in Key Vault,
   not GitHub. Follow the [Resend setup](../docs/azure-advanced-deployment.md#optional-resend-demo-email).
   For custom hostnames, add the parent-zone DNS Edit token as the
   `CLOUDFLARE_API_TOKEN` repository secret. See the
   [public DNS runbook](../docs/components/infrastructure/public-dns.md) for
   token scoping, setup and recovery.

The workflow uses an Entra federated credential for this repository's immutable
GitHub OIDC subject instead of a deployment client secret. The regular
individual release workflows do not consume or update the staff secret or service
keys; the create and reconciliation workflows consume them. The fingerprint key
is used for keyed hashes of secure template inputs, not stored in stack tags.
Environment-scoped
GitHub variables and secrets are not available because these jobs do not
select an environment.
See the [GitHub Actions setup](../docs/azure-advanced-deployment.md#deploy-application-changes-with-github-actions)
for permissions and recreation guidance.

## Bicep settings

[main.bicep](main.bicep) defines the infrastructure parameters and calls the
individual app and bootstrap templates in [apps/](apps/). The
`containerAppEnvironmentName` parameter names the single shared Container Apps
environment. Web apps use public ingress; APIs use internal app-level ingress;
workers and the bootstrap job have no ingress. The create workflow initializes
separate deployment stacks for the shared foundation and each app.
The manual reconciliation workflow updates changed stacks and deletes resources
removed from their templates, including data and child resources. The foundation
stack applies shared resources together; it does not reapply app stacks.
`createSqlServer`
is `true` when creating a SQL server and `false` when updating an existing one;
the quickstart selects this automatically. `deployApps` and `deployBootstrap`
control the corresponding resources. `alertEmail` and `otlpEndpoint` are
optional and can add costs.

`pipelinePrincipalId` is the Entra **object ID** of the user or service
principal granted registry push permission; it is not the subscription ID
returned by `az account show --query id`. `pipelinePrincipalType` must match
that identity. The quickstart supplies the signed-in user and sets the type to
`User`. No SQL administrator password is needed.

The quickstart also creates a public Basic Service Bus namespace and the
`queue-submission-notifications` and `queue-outbox-wakeups` queues using [notifications.bicep](notifications.bicep).
The Mortgage API receives wake-up-queue sender access. The event-driven outbox
publisher receives notification-queue sender and wake-up-queue receiver access,
and the worker's separate identity receives queue-scoped receiver access. A
separate scaler-only identity receives namespace-scoped Service Bus Data Owner;
it is unavailable to the containers. The publisher receives its Service Bus namespace, queue and
event-driven settings from its app template; no Service Bus key is used.
Push checks and individual releases do not reapply the notification module or
Mortgage API settings. Either clean creation action provisions the current
publisher and worker directly. The
[legacy notification procedure](../docs/azure-advanced-deployment.md#legacy-notification-publisher-on-an-existing-deployment)
is only for retaining an already-running split-layout prototype.
It requires the constrained group-scoped role-assignment permissions described
in the [deployment guide](../docs/azure-advanced-deployment.md#one-time-github-deployment-permission).

The example parameters file is illustrative; it does not run the required
bootstrap or configure Entra role assignments by itself. Never put real
secrets in a committed parameters file. Reapplying the full template to an
existing deployment can overwrite app settings, secrets, images and tags.
