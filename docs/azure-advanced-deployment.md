# Advanced Azure deployment and operations
 
Use this guide for the interactive quickstart, notification operations, and
deployment of application changes. For first-time setup, start with the
[setup-from-scratch guide](azure-setup-from-scratch.md). For routine
create/delete runs and recovery after group deletion, use the
[prototype lifecycle guide](AZURE_PROTOTYPE_GUIDE.md).

## Before deploying

- Install Azure CLI with Container Apps commands, `jq`, `openssl` and `curl`.
  Sign in with `az login` and select the intended subscription using
  `az account set --subscription <subscription>`. To automate GitHub setup,
  also install GitHub CLI and sign in with `gh auth login --hostname github.com`
  using an account allowed to manage repository variables.
- The signed-in Azure user needs permission to create a resource group at the
  subscription scope if it does not exist, deploy resources and create role
  assignments in that group. The user also needs Entra permission to assign app
  roles and update the staff registration's authentication settings.
- Set up the Mortgage API and staff app registrations as described in
  [README.md](../README.md#configure-entra-for-staff-and-the-api), including admin
  consent and the staff role assignments.
- Generate two different keys with `openssl rand -hex 32`. Save them in a secure
  password manager and reuse them for retries; do not commit them. Have the staff
  app client secret value ready.
- Check the Azure pricing calculator and Cost Management for your subscription and
  region before deployment. A budget sends alerts; it does not stop charges.

The template requests the Azure SQL free offer for each database, with
`AutoPause` on exhaustion: once a database uses its monthly free allowance, it
becomes unavailable until the following month. Availability of the offer depends
on the subscription and its existing free databases. Running replicas,
maintenance, connections and manual deep checks can consume the allowance even
when nobody is using the apps. In warm mode, Mortgage API readiness checks its
repository and can query SQL; the HTTP liveness checks do not query SQL.
The registry, private endpoints, logging, storage and other resources may
still incur charges.
There is no verified pause/resume feature and no guaranteed £20 monthly cost.
In Azure Cost Management, filter Cost analysis to the resource group and group
by resource to identify actual charges; check the subscription scope for costs
outside the group. Apps configured to scale to zero, one Container Apps
environment, two subnets, two private endpoints and the Basic registry are
important costs to monitor.

These settings are intended to reduce **prototype idle cost**, not to meet
production availability or delivery objectives. For the trade-offs and
recommended production work, see the
[productionisation roadmap](production-readiness-roadmap.md#productionising-the-prototype-cost-safeguards).

The VNet has one delegated Container Apps subnet and a separate
private-endpoint subnet. Customer and staff web apps have public HTTPS ingress.
The APIs use internal app-level ingress, which allows calls from other apps in
the shared environment but does not expose them to the internet. The worker,
publisher and bootstrap job have no ingress. Sharing an environment reduces
the managed-environment quota needed, but provides less network isolation
between web apps, APIs and workers than separate environments. ACR and Service
Bus remain Basic and public as a prototype cost choice.

## Submission notifications

The quickstart provisions a **public** Service Bus Basic namespace with
`queue-submission-notifications` and `queue-outbox-wakeups` queues. Basic does not offer a private endpoint.
SAS authentication is disabled. Mortgage API submission writes a durable
outbox row in the same SQL transaction as the application and audit changes.
A separately deployed `outbox-publisher` Container App scales from zero when
the API sends a wake-up after committing. It claims rows with five-minute SQL
leases and sends messages using its own managed identity, draining batches of
up to 50. It scales back to zero after the queue is idle; scale-down is not
instant. The configured budget is not a spending cap.
The identity receives only `SELECT` and `UPDATE` on `dbo.SubmissionOutbox` and
queue-scoped Service Bus Data Sender on the notification queue and Data
Receiver on the wake-up queue. The API has sender access to the wake-up queue.
The separate Notifications Worker receives with its own identity and records
a simulation in its own SQL database by default. Optional Resend mode sends a
generic email only to a configured demo inbox. Messages contain an event ID,
application ID, type/version and timestamp, not the applicant's email address.

The worker has no ingress and is configured to scale from zero to one replica.
Its separate scaler identity has **Azure Service Bus Data Owner** on the
namespace, following [Microsoft's KEDA example](https://learn.microsoft.com/azure/aks/keda-workload-identity#create-role-assignments).
That role can manage the namespace's entities and send and receive messages:
it is broader than receiver access. Container Apps sets that identity's
lifecycle to `None`, so application containers cannot use it. See
[managed identity lifecycle](https://learn.microsoft.com/azure/container-apps/managed-identity#control-managed-identity-availability).
The worker identity itself has only queue-scoped receive access. The exact
scale-to-zero behavior, including the permissions and isolation, has **not
yet been tested in Azure**.

An earlier API-hosted publisher was observed in Azure; this event-driven
publisher and worker have not been validated there. Health checks do not test
the flow.

### Check a submission notification

1. With the prototype running, submit a fictional application. The Mortgage
   API saves the submission first, then signals the publisher.
   Azure SQL resume or publisher startup can add delay.
2. In Azure Portal, open the `cae-pd-mortgage-prototype` Container Apps environment and select the
   `ca-pd-mortgage-outbox-publisher` app. Inspect its replica and container
   logs for a publish count or error. Then inspect
   `ca-pd-mortgage-notifications` logs for `Simulated notification recorded`. In
   optional Resend mode, look for `Resend accepted email` instead and check
   the controlled inbox; acceptance does not prove delivery.
3. If there is no record, inspect publisher and worker logs, unpublished
   `SubmissionOutbox` rows, and the queue's active and dead-letter counts as
   described under
   [monitoring](#monitoring-retries-and-cost). Check Container Apps system
   logs for scaler authentication errors. Do not treat an empty live stream
   by itself as proof that processing failed or succeeded.

### Legacy notification publisher on an existing deployment

This procedure is only for an already-running split-layout prototype whose
API-hosted notification publisher must be replaced while retaining that
deployment. It is not required after deleting the prototype resources: a clean
creation action deploys the separate publisher, worker and permissions
from scratch. Do not use this procedure to move apps from an older
single-environment layout.

An older deployment can still have the outbox publisher hosted inside
`mortgage-api` and may have sender access assigned to that API identity. The
updated reconciliation deploys the separate event-driven app and assigns the
publisher permission to send to the notification queue. The API identity also
needs sender access to the separate wake-up queue. Existing SQL leases
coordinate publishers during transition. This
stack migration has not been validated live; verify the role assignments in
Azure before and after it. Quickstart refuses to proceed if it detects the
legacy scheduled publisher job; use the one-button reconciliation workflow for
that migration. The reviewed app-plan workflow only releases images and cannot
perform this infrastructure cutover.

1. Complete the updated [one-time setup](azure-on-demand-setup.md#one-time-setup),
   including the outbox-publisher identity and restricted role condition.
2. Run [Everyday changes: one button](AZURE_PROTOTYPE_GUIDE.md#everyday-changes-one-button)
   from `main`. Review the deployment plan; database bootstrap runs before the
   apps, including the event-driven publisher, are updated.
3. Submit fictional customer and staff applications and follow
   [Check a submission notification](#check-a-submission-notification).
   Check publisher replica logs, Service Bus active/dead-letter counts and the
   notification database. Confirm the worker scales back to zero in Azure.

Subsequent pushes run checks but do not build images or change the queue,
permissions, database or running apps. Use the
[release guide](AZURE_PROTOTYPE_GUIDE.md#release-changes-to-an-existing-prototype)
for deliberate updates. A successful submission can precede publishing, because
the event-driven outbox publisher runs later. File and in-memory providers do not create outbox
events. Aspire enables the publisher and worker with its
[local emulator](../README.md#local-notification-processing) by default in
Development; it does not connect to the Azure queue.

### One-time GitHub deployment permission

Follow [one-time setup](azure-on-demand-setup.md#2-allow-the-deployment-identity-to-manage-azure-resources).
It preserves the existing group-scoped condition and adds Data Sender and Data
Receiver for the publisher, Data Receiver for the worker and Data Owner for the
scaler. The existing condition must also permit Data Sender for the Mortgage API
identity, as in the standard deployment permission setup. Re-run the notification
permission setup with an Azure role administrator before deploying this change.
Contributor and any other role assignments remain powerful; inspect them
separately. No new Entra app registration, client secret or Service Bus key
is needed. Register `Microsoft.ServiceBus` if required by the subscription.
Role propagation can take several minutes.

### Monitoring, retries and cost

Wake-up processing depends on scaler polling and cold starts. A failed or
interrupted claim becomes available after its five-minute lease. A SQL commit
and Service Bus wake-up are not atomic; if the API logs `Outbox wake-up failed`
or a wake-up is lost, an independent Container Apps Job attempts to drain
pending rows hourly. Check `job-pd-mortgage-outbox-recovery` execution history
and logs; failures, outages and unexpired leases may delay recovery beyond an
hour and need intervention. The job runs even with no events, may wake SQL and
incurs compute and other costs. Its Azure execution still needs live validation.
Sending followed by a crash can produce
duplicates. The SQL simulation record deduplicates by event ID; Resend mode
uses separate durable state and the safeguards described below. This is
**at-least-once**, not exactly-once delivery. Processing errors are retried by Service Bus and eventually
dead-lettered; invalid events are dead-lettered immediately. Active messages
expire after 14 days and are moved to the dead-letter queue. Dead-lettered
messages are not automatically deleted.

To recover manually after the underlying issue is fixed:

1. Inspect publisher logs and the `queue-outbox-wakeups` active and dead-letter
   counts. Wait at least five minutes after a failed publisher execution so
   its SQL lease can expire. Confirm the publisher's previous execution has
   stopped or completed.
2. In Azure Portal, open the Service Bus namespace, select the
   `queue-outbox-wakeups` queue and open **Service Bus Explorer**. An administrator
   must grant your user Azure Service Bus Data Sender on this queue (or another
   suitable data-plane role); management Contributor alone is insufficient.
3. Send a message containing `publish-outbox`. Verify the publisher scales up,
   drains pending rows and the notification worker processes the notifications.
   Inspect the outbox and logs; a successful send alone does not prove delivery.
   Inspect dead letters separately and do not discard them without review.

### Optional Resend demo email

The default is `simulation`: no email is sent. The optional `resend` mode
sends a fixed generic message to **one operator-controlled inbox**, never to
the applicant address entered by a visitor. Do not enter real mortgage data.
The outbound HTTPS connection to `api.resend.com` uses the ordinary public
internet path; there is no dedicated egress firewall. The worker has no inbound
HTTP endpoint. This integration, its Key Vault reference, SQL migration and
scale-from-zero behavior have **not been validated in Azure or with Resend**.

1. Commit and push these deployment changes to `main` before running setup or
   using the delete workflow: older versions delete the vault. Complete
   [first-time prototype setup](azure-setup-from-scratch.md) and
   [one-time workflow setup](azure-on-demand-setup.md), initially using
   simulation. Create a Resend account, enable MFA and create a **sending-only**
   API key. The script uses `onboarding@resend.dev`, which can send only to
   the email address associated with the Resend account; it cannot send to
   applicants or other demo viewers. See [Resend API keys](https://resend.com/docs/create-an-api-key)
   and [test sender restrictions](https://resend.com/docs/knowledge-base/403-error-resend-dev-domain).
2. From the repository root in a private local terminal or Azure Cloud Shell,
   with this repository checked out, sign in as an Azure role administrator
   and GitHub repository administrator:

   ```bash
   az login
   az account set --subscription "<subscription-id>"
   gh auth login --hostname github.com
   bash infra/setup-resend.sh
   ```

   Azure CLI, GitHub CLI and `jq` are required. If already signed in to Cloud
   Shell, check the selected account rather than signing in again. Enter the
   configured `owner/repository`, a globally unique Key Vault name, the Resend
   account email and an optional daily limit. Review the subscription, group,
   repository, vault and role grants before confirming. Do not run this script
   concurrently with a deployment or deletion workflow. The script checks the
   selected subscription and tenant against the GitHub variables and requires
   the retained notification identity. It creates or verifies a tagged,
   dedicated Standard vault, grants the signed-in user **Key Vault Secrets
   Officer** and the worker **Key Vault Secrets User** at vault scope, and
   waits briefly for secret-access propagation. These grants remain in place.
   The signed-in administrator must be able to create vaults, list soft-deleted
   vaults and assign these roles; the script cannot grant itself those rights.
3. Paste the sending-only API key at the hidden prompt. It is written to a
   private temporary file for Azure CLI and removed on normal exit; abrupt
   termination can leave that file behind. It is never passed as a command
   argument or stored in GitHub. Avoid shared or logged terminals.
   Save the key securely for recovery. The script sets the recipient as a
   GitHub secret, configures the sender, vault and limit as repository
   variables, and enables Resend last. The recipient is also a Container Apps
   secret. The script does not read or verify the Resend account's address or
   test the key with Resend. Rerunning preserves an existing key unless you
   explicitly choose to replace it. It refuses to adopt an unrecognized vault
   or automatically recover a soft-deleted vault. If any step fails, partial
   Azure or GitHub changes may remain; review the error and rerun after fixing
   it. Keep `RESEND_VAULT_NAME` configured for guarded cleanup.
4. For an existing prototype, wait for a successful push build and run
   **Deploy prototype changes**; the bootstrap
   migration runs before the worker update. If the prototype was normally
   deleted, run the chosen cold or warm creation action instead. Neither workflow needs the API
   key in GitHub: the worker reads the retained vault through its managed
   identity. For a local interactive quickstart, export the notification
   settings securely in the invoking environment; the API key stays in Key Vault.
5. Submit fictional data, inspect publisher and worker logs and check the demo
   inbox. `Resend accepted email` means the provider accepted the request,
   not that it arrived. There is no delivery webhook. A request can wake
   SQL and Container Apps and incur Azure charges.

The vault is a separate, optional deployment, not part of the foundation
stack. Its public endpoint is protected by Azure RBAC, not a private endpoint.
The deployment identity does not need secret-read access; however, anyone able
to change the worker image or list its Container Apps secrets may be able to
obtain the value. Review management permissions. Using a different sender or
recipient requires the appropriate verified Resend domain and manual settings;
the setup script deliberately configures only the free test sender.

The worker counts **each attempted provider request** against its UTC daily
limit in notifications SQL, including failed attempts. It reserves a lease and
a payload fingerprint before sending, uses `submission/<event-id>` as the
Resend idempotency key and records a provider ID on acceptance. At most three
attempts are made in one processing pass; long rate-limit delays, quota
exhaustion, invalid requests and exhausted retries go to the dead-letter queue
for review. A busy lease, changed sender/recipient or an unconfirmed attempt
older than 23 hours also requires review. This conservative window is shorter
than Resend's [24-hour idempotency retention](https://resend.com/docs/dashboard/emails/idempotency-keys).
The fingerprint is pseudonymous data and must be protected. There is no
automatic cleanup or scheduled retry for these records.

Before replaying a dead letter, check the event ID, SQL state and Resend
dashboard, resolve the underlying fault, and determine whether an email might
already have been accepted. Never assume a timeout means it was not sent.
After the idempotency window, replay could create a duplicate; an ambiguous
record is intentionally blocked for operator review. Resetting or deleting
SQL state can also permit duplicates and resets the daily counter. The limit
does not cover other applications using the Resend account and is not a
guaranteed spending cap.

To disable sending, set `NOTIFICATIONS_MODE` to `simulation` and reconcile,
leaving the vault name and recipient configured for that update. This retains
the secret references while the old revision is deactivated; only remove the
recipient configuration in a subsequent reconciliation. It does not delete
the vault or revoke the provider key. Already simulated events are not emailed
after switching modes, and an unresolved email attempt cannot be replaced by a
simulation. In-flight sends may still finish during the transition. For rotation, create
a new scoped Resend key and add a new Key Vault secret version. The versionless
reference is refreshed within 30 minutes and active revisions using it in an
environment variable are restarted; verify the new key works before revoking
the old key. See [Container Apps secret rotation](https://learn.microsoft.com/en-us/azure/container-apps/manage-secrets#reference-secret-from-key-vault).
Never log the values. Normal **Delete prototype resources** retains the vault,
its key and role assignments when its name matches `RESEND_VAULT_NAME` and
its tags match the prototype; retain the variable for cleanup. An unrecognized
vault blocks cleanup. A normal cold or warm creation action then reuses it without
re-entering the key. Deleting the entire resource group also deletes the
vault and its role assignments. Key Vault soft-delete can reserve its name:
an administrator must inspect and explicitly recover it before running setup
again. Alternatively, choose a new vault name; first review and remove the old
`RESEND_VAULT_NAME` repository variable so the script can configure the new
one. Do not remove it while the old vault still exists in the group, because
guarded cleanup would stop. For a deleted group, first run the
[recovery script](azure-setup-from-scratch.md#recovery-after-deleting-only-the-resource-group)
in simulation with notification variables cleared from its environment:

```bash
NOTIFICATIONS_MODE=simulation RESEND_VAULT_NAME= RESEND_RECIPIENT= bash infra/recover-prototype.sh
```

Then recover the old vault or choose a new one, rerun Resend setup and
reconcile. Do not run GitHub create/reconcile with the old Resend settings until
the vault and access are restored. A vault outside the group is not removed by
the prototype workflow.

Resend's [Free plan](https://resend.com/pricing) currently includes 3,000
emails/month and 100/day; quotas and rates may change. The retained Standard
vault has no fixed vault charge for this secret, but secret operations are
billable. SQL, worker compute, logs and network usage can also incur Azure
costs. Azure budgets do not cap charges and do not cover a separate Resend bill.

For automatic post-deployment and on-demand deep checks, configure a separate `OPERATOR_HEALTH_KEY`:
generate 32 random bytes with `openssl rand -hex 32`, store the output in a
password manager, and add it as a GitHub Actions repository secret of that
name. Run **Deploy prototype changes** to apply it, or set the exported
`OPERATOR_HEALTH_KEY` environment variable when running the interactive
quickstart. Do not reuse another application's key. If the key is absent,
customer `/health/deep` and `/health/dependencies` return 503 without checking
dependencies; a startup warning is logged. An invalid configured key prevents
startup. The key must be 64 hexadecimal characters.
The Staff Web admin customer check uses the same key; it is stored as a
Container Apps secret in both web apps. Deploy both apps when rotating it.

After the deployment steps succeed, the creation actions and **Deploy
prototype changes** perform the check once and report the result in the run summary.
Without the secret, the check is explicitly skipped. Transient errors are
retried for up to four minutes, with at most 16 attempts. A failed check fails
the workflow but does not roll back changes already deployed. Selective release
workflows do not run it. The check can wake apps and SQL, incurring charges; it
is not a keep-alive or continuous monitoring.

The deep check tests customer sessions, mortgage SQL, Products and Eligibility,
and can wake them from idle. Retry after cold starts. It does not test Blob,
the notification pipeline or staff sign-in. Both customer dependency endpoints
require the key in `X-Operator-Key` and are rate-limited per replica. On a
trusted computer, enter the hostname and key at the prompts:

```bash
read -r -p "Customer hostname (without https://): " customer_host
read -r -s -p "Operator key: " operator_health_key; echo
printf 'header = "X-Operator-Key: %s"\nurl = "https://%s/health/deep"\n' \
  "$operator_health_key" "$customer_host" | curl --config - --include
unset operator_health_key
```

The key is passed to curl on standard input, not as a command argument. Never
include it in URLs, logs or chat. Rotate it by updating the repository secret
and reconciling; the new key takes effect with the new app revision. A wrong or
missing key returns 403 when configured; an absent configuration or unhealthy
dependency returns 503. HTTP 200 does not prove the complete
customer journey is working. Staff `/health/deep` requires staff authentication.
When a required service is unavailable, the web apps display a temporary
unavailability message; for an uncertain submission result, check the
application status before retrying.

Inspect the publisher app's replica logs, unpublished `SubmissionOutbox` rows,
worker error logs,
the queue's active/dead-letter counts, and `SimulatedNotifications` in the
private `sqldb-notifications` database. In the Azure portal, use Service Bus Explorer with suitable Entra
data-plane permissions to peek at dead-lettered messages and their reasons.
After fixing the cause, resend a valid message with its original message ID;
resending leaves the original in the dead-letter queue, so explicitly remove it
only after checking the result. There is no automated dead-letter replay, alert,
outbox/inbox cleanup or retention policy in this prototype.

Basic has usage-based operation charges rather than the Standard tier's hourly
base charge. Microsoft retail pricing checked for UK South was approximately
£0.0376 per million operations; rates and exchange rates change, and polling,
retries and management operations also count. SQL polling, Container Apps,
logging and network usage can add cost. Check
[Service Bus pricing](https://azure.microsoft.com/pricing/details/service-bus/)
and actual Cost Management charges; the £20 budget is not a spending cap.

## Deploy

Use this interactive path for a first deployment or after deleting the
prototype resources. For the normal one-click cycle, use
[Run the workflows](AZURE_PROTOTYPE_GUIDE.md#run-the-workflows) instead.

1. Complete [Before deploying](#before-deploying) and the registration steps in
   the [first-time guide](azure-setup-from-scratch.md). In a terminal at
   the repository root, sign in and check the subscription:

   ```bash
   az login
   az account set --subscription "<subscription-id>"
   az account show --output table
   ```

2. Verify the displayed subscription and tenant, then run:

   ```bash
   bash infra/quickstart-deploy.sh
   ```

   This defaults to cold mode. To use warm mode, run
   `DEPLOYMENT_MODE=warm bash infra/quickstart-deploy.sh` instead. This local
   setting is recorded on the Azure resource group for later deployments; see
   [deployment modes](deployment-modes.md#choose-a-mode-when-creating).

3. Enter the resource group name and, if it is new, its region. For registry,
   SQL server and storage, either accept the suggested names for a new
   deployment or enter the original names for a retry. Record these names.
4. Enter the Mortgage API and Staff Web **client IDs**, the staff secret
   **value**, and the two different service keys. Secret prompts do not echo
   input; type or paste the value and press Enter.
5. At the GitHub setup prompt, enter `n` for manual setup if this is the first
   time and the existing deployment app, federated credential and GitHub
   variables are not ready. The default is **yes**. If choosing automatic
   setup, enter and check the exact `owner/repository` when prompted.
6. Read the subscription, resource names, callback and GitHub summary. Only
   if everything is correct, type `yes` to start. Existing app settings,
   images and secrets may be overwritten. Otherwise stop and correct the
   inputs. Wait for the process to finish and record the displayed URLs.
7. Open both URLs and test sign-in and a fictional application. If a command
   fails, read its error and inspect the resource group and costs before a
   retry. See [staff troubleshooting](#staff-sign-in-troubleshooting) and
   [workflow troubleshooting](AZURE_PROTOTYPE_GUIDE.md#workflow-troubleshooting).

Confirm the subscription, resource group, resource names, staff registration
and GitHub repository carefully. If the group is missing, choose its region and
the script creates it only after confirmation. It deploys the foundation,
assigns the customer managed identity its API role, builds eight images, runs
the private database bootstrap, deploys seven apps including the event-driven
publisher,
adds the staff URL's `/signin-oidc` and `/signout-callback-oidc` paths without
removing existing redirect URIs, and checks public readiness. Avoid changing
the registration concurrently.

For automatic GitHub setup, the repository must already have the correct
`AZURE_CLIENT_ID` and `AZURE_TENANT_ID` repository variables and an existing
deployment app with the correct OIDC federated credential. The selected tenant
must match. The script grants the Azure permissions and, after readiness,
updates `AZURE_SUBSCRIPTION_ID`, `AZURE_RESOURCE_GROUP` and
`AZURE_CONTAINER_REGISTRY` in the confirmed repository. It does not create an
Entra app or federated credential. Its queue-scoped condition covers only the
publisher sender and worker receiver assignments on the notification queue;
the wake-up queue assignments and namespace-scoped scaler assignment require
the group-scoped condition. Neither condition grants
runtime data access. Complete the
[group-scoped setup and notification extension](azure-on-demand-setup.md#2-allow-the-deployment-identity-to-manage-azure-resources)
for either GitHub deployment path. Choose no for manual GitHub setup if this
is a first-time setup or GitHub CLI is unavailable.

The script exits on failure; partial Azure resources and configuration changes
remain and can be billable. GitHub variable updates can also be partial. Correct
the error and retry with the same names and API keys. It detects an existing SQL
server and omits its creation-only administrator settings on subsequent runs.
Readiness checks do not verify sign-in, document uploads or a complete
submission. Test those separately with fictional data.

For retries, specify the same registry, SQL and storage names rather than accepting
new random defaults; otherwise additional billable resources can be created.
Reapplying the quickstart to an existing deployment also reapplies the full Bicep
template, including app images, settings and secrets. Supply the currently valid
staff secret and the matching API keys; it can overwrite changes made in Azure
Portal. Run it from the intended source revision and do not run it at the same
time as the GitHub workflow.

### Staff sign-in troubleshooting

- `AADSTS650053`: on the configured Mortgage API app registration, verify that
  the delegated scope has the exact value `Mortgage.Staff` and is enabled.
  Add that delegated permission to the Staff Web registration.
- Admin consent required: an authorized tenant administrator must grant consent
  for that permission on Staff Web's **API permissions** page.
- `AADSTS7000215`: check that the Staff Web secret is the secret **value** for
  the deployed Staff Web client ID, not its ID, and has not expired. If updating
  `staff-client-secret` in the Container App, restart the active revision or
  deploy a new revision to pick it up. Retain the current value for later
  quickstart deployments.
- Staff access denied: check that the signed-in user is assigned to the
  `MortgageStaff` role on both enterprise applications. Each registration's
  enabled role must have **Value** exactly `MortgageStaff` and allow
  Users/Groups; the display name alone is not sufficient. Sign in again after
  assignments change.

The staff Container App's console logs can help identify errors:

```bash
az containerapp logs show -g "<resource-group>" -n staff-web --type console --tail 100
```

Redact personal data, tokens, authorization codes and secrets before sharing logs.

## Deploy application changes with GitHub Actions

GitHub Actions builds and tests pull requests and pushes to `main`; pushes do
**not** build images, deploy apps, apply infrastructure or run migrations.
The manually triggered reconciliation builds images and applies owned changes.
The manual release and
infrastructure workflows are untested against live Azure. For the complete
release procedure, see the
[step-by-step guide](AZURE_PROTOTYPE_GUIDE.md#release-changes-to-an-existing-prototype).

1. In Entra, create a **separate** single-tenant app registration for deployment,
   with no redirect URI required. On the registration, open **Certificates &
   secrets → Federated credentials → Add credential**, and select **Other
   issuer**. Create a credential with:

   | Field | Value |
   | --- | --- |
   | Issuer | `https://token.actions.githubusercontent.com` |
   | Subject identifier | `repo:eyeballpaul@3922189/Mortgage-Processing-Application@1437634495:ref:refs/heads/main` |
   | Name | `github-main-immutable` |
   | Audience | `api://AzureADTokenExchange` |

   The subject above is the immutable subject emitted by this repository's
   `main` workflow. A fork, renamed or transferred repository, or customized
   GitHub OIDC subject may need a different value. Match the exact subject in
   the GitHub login log; see [GitHub's Azure OIDC guidance](https://docs.github.com/en/actions/how-tos/secure-your-work/security-harden-deployments/oidc-in-azure).
   Grant the deployment app's service principal **Contributor** on the existing
   resource group, plus the constrained role-assignment permission in
   [One-time GitHub deployment permission](#one-time-github-deployment-permission).
   The workflow uses OIDC and does not need a client secret.
   Protect `main` and restrict who can change the workflow: the federated
   identity can update the resources in that group.
2. In GitHub, under **Settings → Secrets and variables → Actions → Variables**,
   add **repository variables** `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`,
   `AZURE_SUBSCRIPTION_ID`, `AZURE_RESOURCE_GROUP` and
   `AZURE_CONTAINER_REGISTRY`. Use the deployment app's application (client)
   ID, its directory (tenant) ID and the existing resource names, not the staff
   app client ID. Use the registry name without `.azurecr.io`. Do not put secret
   values in these variables; this workflow does not use environment variables
   from a GitHub environment.
3. Commit and push to `main`, then follow the
   [release steps](AZURE_PROTOTYPE_GUIDE.md#release-changes-to-an-existing-prototype).
   The plan compares each app's recorded commit, digest and active revision
   with the target commit, including project references and linked files.
   Unknown baselines are selected conservatively. **Deploy prototype changes**
   reconciles the shared stack, builds needed images and runs bootstrap when
   needed before updating apps. The older reviewed-plan and individual release
   workflows remain optional; their artifacts come from a manually started
   full build. The operator must review schema compatibility.

The customer project directory is `PD.Mortgages.Customer.Web`, while its Azure
app is `ca-pd-mortgage-customer-web` and image is `mortgages-web`. Registry builds, stored images, running apps
and databases may incur charges. GitHub Actions usage may also be billed by
GitHub depending on repository visibility, plan and usage; that billing is
separate from an Azure budget.

### GitHub deployment troubleshooting

- If Azure login reports that `client-id` or `tenant-id` is missing, verify
  `AZURE_CLIENT_ID` and `AZURE_TENANT_ID` are populated as repository variables
  with those exact names. Also check `AZURE_SUBSCRIPTION_ID`.
- `AADSTS700213` means Azure found no matching federated credential. Check the
  issuer, audience and exact subject shown by the login step against the
  credential on the app identified by `AZURE_CLIENT_ID`. This repository uses
  the immutable subject above, not the older name-only subject.
- If deployment reports a legacy consumer or a missing `notifications-worker`,
  follow the [legacy notification procedure](#legacy-notification-publisher-on-an-existing-deployment)
  only if you are retaining an already-running split-layout prototype. A clean
  creation deploys the worker from scratch.
- After correcting the configuration, inspect any partial update before retrying.
  Run a fresh preview if infrastructure changed since review. Readiness checks
  do not replace testing staff sign-in and a full journey with fictional data.

