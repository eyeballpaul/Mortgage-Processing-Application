# Azure prototype: create, delete and recreate

The quickstart deploys two public web apps, three APIs and the workers in one
Container Apps environment. The web apps have public ingress; the APIs have
internal app-level ingress and are reachable only within that environment.
Four SQL databases and private SQL and Blob endpoints use one VNet with a
dedicated Container Apps subnet and a separate private-endpoint subnet. Azure
Container Registry and Service Bus remain Basic and publicly reachable with
identity-based access. This is a prototype: use fictional data only. To reduce
idle cost, the web apps and APIs default to scaling to zero; the event-driven
outbox publisher and notification worker also scale to zero. Choose
[cold or warm mode](deployment-modes.md) for the web apps and APIs. The
complete publisher, worker and scaling behavior has not been validated live.
These choices trade
availability and delivery guarantees for lower prototype cost; see the
[productionisation roadmap](production-readiness-roadmap.md#productionising-the-prototype-cost-safeguards).

Scaling to zero is not a whole-environment pause: other resources may still
incur charges, and the budget is an alert, not a spending cap. The SQL free
offer can make a database unavailable until the following month if its free
allowance is exhausted. For cost, health-check and manual notification recovery
details, see [monitoring, retries and cost](azure-advanced-deployment.md#monitoring-retries-and-cost).

For detailed first-time setup, see the [setup-from-scratch guide](azure-setup-from-scratch.md).

## Choose where to start

1. **New to this project or Azure?** Follow the
   [setup-from-scratch guide](azure-setup-from-scratch.md) in order. It
   explains accounts, tools, Entra registrations and the first deployment.
2. **Already completed the first deployment?** Follow
   [one-time setup](azure-on-demand-setup.md#one-time-setup) to enable the
   GitHub workflows.
3. **Already completed one-time setup?** Go straight to
   [run the workflows](#run-the-workflows). You do not need to recreate the
   Entra registrations or re-enter the stored GitHub secrets each time.
4. **Deleted the entire resource group?** The workflows cannot recreate it or
   the managed identities. Follow [resource-group recreation](#after-deleting-the-resource-group)
   and repeat the one-time setup if required.
5. **Need the manual quickstart, notification operations or application-only
   deployment?** See the
   [advanced deployment guide](azure-advanced-deployment.md).

Throughout these guides, replace text inside `<angle-brackets>` with your own
value, without the brackets. A **client ID** identifies an application; an
**object ID** identifies a particular directory object. They are not
interchangeable. A **secret value** is a password: never put it in Git, a
repository variable, a screenshot, an issue or chat. Portal labels can change;
stop and check rather than guessing if a step looks different.

## On-demand GitHub workflows

The **Create prototype - cold**, **Create prototype - warm** and **Delete
prototype resources** workflows are an
alternative to running the interactive quickstart. They require the one-time
setup linked above. Earlier versions of creation and deletion were tested
against live Azure; deletion required a retry because a DNS link was still
being removed. The updated worker and link deletion ordering have mock tests
but have not yet been tested live.

The delete workflow removes recognized prototype resources and their data,
including SQL databases, blobs, the Service Bus queue, images, and the Log
Analytics workspace and its logs. The workspace is permanently deleted so its
name can be reused. It retains the resource group, nine managed identities,
group-scoped permissions and, if configured, the tagged Resend vault and its
key. It also retains the Document Intelligence F0 account and its classifier;
the separate fictional-training storage account is deleted. An optional owned
Cloudflare records are removed before the apps. A legacy Azure public DNS zone,
if still present, is retained and billed until separately removed. See the
[public DNS runbook](components/infrastructure/public-dns.md).
If it finds an unrecognized resource or a resource
without the expected prototype tags, it stops **before deleting resources** and
lists the resource for review; a billable resource may remain. Child resources
of a recognized prototype resource can be deleted with their parent, even if
they were not individually created by the prototype. It removes the
private DNS virtual network links within recognized zones before deleting the
VNet and DNS zones, including links not created by the prototype. It removes the
current deployed staff app's two callback URIs while preserving other staff
registration settings. When configured, it also removes the two prototype
custom-domain callbacks. Older callbacks from previous deployments must be
reviewed separately.

The prototype Mortgage API seeds 17 fictional staff applications and, when a
test customer is configured, 16 customer applications. **The first startup of
this version retires the previous 12 seeded examples, including edits and
documents:** audit entries are retained and document cleanup is asynchronous.
Unrelated applications are unaffected. New examples and tombstones are not
overwritten or recreated. See the [scenario and account setup guide](components/apps/mortgage-api.md#fictional-demo-applications)
for the scenarios and account-change precautions. Seeded reviews and
verification are simulated; seeding does not invoke AI or enqueue
notifications. SQL and Blob writes are not atomic; after a failure, startup
retries matching partial documents but fails rather than overwriting
conflicting content. The delete
workflow deletes the prototype document storage account, including seeded and
other document blobs, as well as the separate training storage account.
Azure retention, soft deletion, backups, resources outside this group and
Document Intelligence operation results may have separate lifecycles; do not
interpret resource deletion as proof of immediate irreversible erasure.

### Prototype document analysis

The foundation provisions an F0 Document Intelligence account and a separate
storage account for generated fictional training examples. The storage endpoint
is public HTTPS, but anonymous access and shared keys are disabled. The API
uses its managed identity; the Document Intelligence system identity reads the
training container. Never put customer documents in this training account.

For an existing installation, an Azure role administrator must rerun
`infra/setup-deployment-permissions.sh` with `AZURE_RESOURCE_GROUP`,
`AZURE_CLIENT_ID` and `AZURE_STORAGE_ACCOUNT` set. Review both prompts and the
displayed condition. It creates the F0 account if needed. If an existing
condition has an unfamiliar format, the script displays it and asks for
explicit approval to preserve it unchanged before offering the update; cancel
if you cannot verify it. It then asks for confirmation of the complete
condition. No existing permission is removed.
The standard initial setup runs this step as part of finalization. A retained
or newly created account must have the expected tags, F0 SKU, disabled local
authentication and system identity. F0 availability and quotas can prevent
deployment; there is no automatic paid-tier fallback.

Cold and warm creation and **Deploy changes** train and check the classifier
after provisioning the foundation. The interactive quickstart does not train
it; run one of those workflows after completing permissions setup. Training
uses 15 generated PDFs and six fictional evaluation PDFs. It consumes F0
analysis allowance, as do staff requests (classification plus layout for a
recognized type). Storage and other infrastructure may incur charges. Check
[Document Intelligence limits](https://learn.microsoft.com/azure/ai-services/document-intelligence/service-limits)
and [pricing](https://azure.microsoft.com/pricing/details/ai-document-intelligence/)
for the selected region and subscription.

The training account keeps readiness and pending markers. A failed or uncertain
attempt blocks automatic retries to avoid duplicate service operations; inspect
the classifier, Azure operation history, training blobs and quota before an
administrator decides how to recover. Do not blindly remove the pending marker.
Deleting training storage while retaining the AI account removes the markers;
the next creation evaluates the retained classifier again and consumes quota.
Deleting the entire resource group may soft-delete the AI account and prevent
name reuse; review Azure's recovery and purge procedures before recreating it.

This feature and its Azure deployment have not yet been validated live. The
classifier and 0.65 confidence threshold are not validated for real documents;
staff must check every suggestion, and unknown documents may be misclassified
with high confidence. Use fictional data only. See the
[Document Intelligence operations page](components/infrastructure/document-intelligence.md)
and [ADR-0019](adr/0019-staff-mediated-document-analysis.md) for the full data
flow, supported fields, limitations and production requirements.

### Run the workflows

#### Create when needed

1. If you have already run **Delete prototype resources**, proceed directly:
   the workflow retains the resource group and identities, and either creation
   action deploys the current single-environment layout from scratch. If
   an earlier two-environment deployment or failed attempt remains, back up
   anything needed and run **Delete prototype resources** before creating this
   layout. Do not try to move existing apps between environments in place;
   deletion permanently removes SQL, Blob, queue, image and log data.
2. Complete the [repository secret setup](azure-on-demand-setup.md#5-store-github-repository-variables-and-secrets),
   including `DEPLOYMENT_FINGERPRINT_KEY`.
3. Make sure the workflow and script changes you intend to use have been
   committed and pushed to `main`. In GitHub, open the repository →
   **Actions → Create prototype - cold** or **Create prototype - warm**.
   Select **Run workflow**, choose `main`, and select **Run workflow** again.
   If the workflow or button is missing, check that the files are on the
   default branch and that GitHub Actions is enabled for the repository.
4. Open the new run. Wait for a green check; building images and creating
   Azure resources can take time and incur charges. If it fails, open the
   failed step, read the first useful error and follow
   [troubleshooting](#workflow-troubleshooting). Partial resources may remain.
   The final customer deep-health step is described
   [below](#everyday-changes-one-button).
5. On the successful run's **Summary**, open **Customer app** and confirm the
   page loads. Open **Staff app**, sign in as an assigned staff user, and
   confirm it loads.
6. Submit an application with **fictional data only** and check it appears in
   Staff Web. For notifications, follow the
   [worker verification steps](azure-advanced-deployment.md#check-a-submission-notification).
   Processing may take time; by default no email is sent. If explicitly enabled,
   [Resend demo email](azure-advanced-deployment.md#optional-resend-demo-email)
   goes only to the configured demo inbox. Also test a staff
   submission and document upload if needed.

#### Delete when finished

**This permanently deletes prototype databases, blobs, queue data, images and
logs.** Back up anything needed first. The resource group, nine identities,
Entra registrations, GitHub configuration, group permissions and configured
Resend vault and its key remain.

1. In GitHub, open **Actions → Delete prototype resources → Run workflow**.
   Select `main`, then **Run workflow** again.
2. Open the new run and wait for a green check. A failure can leave billable
   resources behind. Read its log and follow
   [troubleshooting](#workflow-troubleshooting); do not assume cleanup succeeded.
3. In Azure Portal, open **Resource groups → your group → Resources** and
   check for unexpected resources. The nine named managed identities,
   Document Intelligence account, configured Resend vault and any legacy
   Azure public DNS zone are retained. The workflow also checks the separate
   deployment-stack inventory; these stacks may not appear in the resource
   list. Check for additional resources and costs elsewhere in the subscription.
4. Open **Cost Management + Billing → Cost analysis** at the subscription
   scope. Review charges by resource, and check again later because charges can
   arrive late. The budget is an alert, not a spending cap.

#### Workflow troubleshooting

1. Open the relevant run under **Actions**. Select its failed job and expand
   the first failed step. Share only the error code and message if asking for
   help; redact IDs where possible, and never share secrets, tokens or full
   authentication claims.
2. For `Insufficient privileges` before foundation deployment, verify the
   two Graph **application** permissions show **Granted**, the correct
   service principal has the assignments, and Staff Web ownership is correct.
   Check the specific failing operation before changing permissions.
3. If deletion reports an unrecognized resource, missing tag or invalid DNS
   link, inspect it and its costs. The workflow deliberately stops; do not
   delete unrelated resources just to make it pass.
   If creation reports an unexpected deployment-stack owner or managed
   resource after an older cleanup, inspect the stack and its managed resource
   before taking action. Older cleanup runs could leave deployment stacks
   behind even when they reported success. Do not delete a stack with
   `deleteResources` merely to bypass this check.
4. If Azure reports a conflict or operation in progress, check **Resource
   group → Activity log** for the failed operation's error code and message.
   Wait for any related operation to finish, correct the cause, then use
   **Re-run jobs → Re-run failed jobs**. Deletion can have partially completed.
   For `ConflictingDatabaseOperation` during creation, the quickstart retries
   up to three times, waiting one, two and three minutes, but only when every
   reported deployment error is that SQL conflict and the phase is not creating
   the SQL server. The same retry schedule applies to a single internal
   provider error updating the configured Document Intelligence account during
   a phase that is not creating the SQL server. Original Azure errors remain in
   the log. If retries are exhausted, or server creation fails, wait for the
   operation to finish and retry the same cold or warm creation action with
   the same names and secrets.
   Avoid running another deployment at the same time. A re-run uses the code
   from the original run; start a new action after updating `main` to use a
   newer retry implementation.
5. For `MaxNumberOfRegionalEnvironmentsInSubExceeded`, Azure has reached the
   regional managed-environment limit. This layout needs one environment, so
   first remove any leftover prototype environments from failed or earlier
   two-environment deployments. The Container Apps list can omit failed
   environment resources; inspect the underlying Azure resources:

   ```bash
   az resource list --subscription <subscription-id> \
     --resource-type Microsoft.App/managedEnvironments \
     --query "[?location=='uksouth'].{name:name,resourceGroup:resourceGroup,state:properties.provisioningState}" \
     --output table
   ```

   Use **Delete prototype resources** to clean up confirmed prototype
   resources; it retains the resource group and identities. Remove only
   confirmed prototype resources; do not delete environments belonging to
   other workloads. Verify that no earlier prototype environment remains
   before retrying the selected creation action. A limit of one is sufficient for this prototype if
   no other environment must remain in the region. If other workloads need
   environments there too, request a total limit that includes those
   environments plus this prototype in **Azure Portal → Quotas → Azure
   Container Apps → Managed Environment Count**. See Microsoft's
   [Container Apps quota guidance](https://learn.microsoft.com/azure/container-apps/quotas).
6. After any failed or partial cleanup, check the resource group and Cost
   Management. For login and staff errors, see
   [GitHub deployment troubleshooting](azure-advanced-deployment.md#github-deployment-troubleshooting)
   and [staff sign-in troubleshooting](azure-advanced-deployment.md#staff-sign-in-troubleshooting).

Image builds, releases, infrastructure changes and both on-demand workflows share a
GitHub concurrency group. Do not start a manual quickstart concurrently, and
avoid queuing multiple lifecycle runs: GitHub may replace a pending run.
Pushes to `main` never build images or deploy applications. A missing registry
does not prove that all billable
resources are gone. Readiness does not test sign-in, uploads or a full submission.

## Release changes to an existing prototype

Earlier creation and reconciliation runs succeeded in Azure. The newer
immutable-creation and targeted-build changes still require live validation.
Use fictional data, review backups and costs, and test the complete journey
before an interview. A push runs checks but does not build images, deploy apps,
apply infrastructure or migrate databases.

### Initial managed deployment from a clean resource group

1. Commit and push these workflow changes to `main`. Wait for **Build, test and
   security checks** to succeed.
2. Add the four repository secrets described in
   [one-time setup](azure-on-demand-setup.md#5-store-github-repository-variables-and-secrets),
   including a new, stable `DEPLOYMENT_FINGERPRINT_KEY`.
3. If you have already deleted the prototype resources, do not run the delete
   workflow again. Under **Actions**, select **Create prototype - cold** or
   **Create prototype - warm**, then **Run workflow → main**.
   Creation builds and deploys the current topology, runs the bootstrap, and
   initializes deployment-stack ownership. No separate subnet or app
   migration is part of this clean deployment.
4. If creation fails, inspect the logs and any billable resources before
   retrying or deleting.

Use either creation action for a fresh environment. For routine changes, use
the reconciliation workflow below; it preserves the saved mode. See
[deployment modes](deployment-modes.md#choose-a-mode-when-creating).

Creation validates the retained identities and selected mode, deploys the full
foundation and apps, and initializes deployment-stack ownership. It rebuilds
all eight images and runs database bootstrap, without requiring a successful
push build. GitHub creation deploys immutable image digests and verifies the
running images before recording their commit-and-digest baselines. Local
interactive creation uses `latest` and remains conservative on the next
update. The first reconciliation after creation may rerun bootstrap because
the foundation migration baseline is not assumed from creation.
Deploy changes requires existing stack ownership and a successful
push build, then plans selective updates. Both paths use the same pipeline stage
order: foundation, image builds, database bootstrap, applications and
finalization. They share the image builder and stack-application operations,
but use different stage implementations where initialization and incremental
reconciliation require different safeguards. Creation is not a selective deployment.

### Everyday changes: one button

1. Make and test your changes, then commit and push to `main`.
2. Open **Actions → Build, test and security checks** and wait for the push run
   for that commit to succeed. The commit alone does not deploy anything.
3. Review any data loss and database compatibility implications. Open
   **Actions → Deploy prototype changes → Run workflow**, select `main`,
   then select **Run workflow**. No run ID is needed.
4. Open the run and wait for success. It checks the successful push build,
   updates the shared infrastructure stack if its template or inputs changed,
   builds affected images, and runs migrations before dependent apps when
   needed. It updates changed app stacks and images and deletes removed app
   stacks. A shared foundation change reapplies its shared resources together;
   unchanged application stacks are not reapplied unless their app or job is
   missing and has been planned for recreation.
5. Test customer and staff sign-in, a fictional submission, uploads and
   notifications as appropriate. Running resources and image builds cost
   money; the budget is an alert, not a cap.

After successful deployment steps, the creation actions and **Deploy prototype
changes** run a one-off customer deep health check if the optional
`OPERATOR_HEALTH_KEY` repository secret is configured. The run summary reports
pass, failure or an explicit skip when the key is absent. The check retries
transient failures for up to four minutes (at most 16 attempts); if it fails,
the workflow fails, but deployed changes are not rolled back. It can wake apps
and SQL and incur charges; it is not continuous monitoring. It checks customer
sessions, mortgage SQL, Products and Eligibility, not staff sign-in, Blob or
notifications. A pass does not prove a complete user journey or keep services
warm. Selective release workflows do not run this check. See the
[operator instructions](azure-advanced-deployment.md#submission-notifications)
for setup and a manual check.

**Deletion is automatic:** removing a managed resource from its stack's
template can permanently delete that resource, its children and their data.
Unrelated top-level resources are not intentionally managed. Use
expand-and-contract migrations: old and new app versions may coexist, and the
workflow cannot prove schema compatibility. A failure may leave partial
infrastructure, migrations or releases; inspect the error and retry after
checking the current state. A timed-out bootstrap may still be running.
If migration-marker validation fails after bootstrap succeeds, inspect the
foundation stack and bootstrap execution before retrying; app releases have
not yet run, but infrastructure and database changes may already be present.
The workflow preserves the applied foundation inputs for the marker and
refuses to record it if the foundation changed. A retry can run bootstrap
again when no matching marker was recorded.
Stack fingerprints detect changes to templates and supplied parameters, not
every manual change made directly in Azure. Missing apps and the bootstrap
job are detected separately and planned for recreation. If Azure was edited
outside the workflows, inspect it and recreate the disposable prototype if needed.

For a new app, register its project and image in `infra/deployment/services.sh`
and add its app template and parameters; for removal, remove its registration
and template references. Update `infra/main.bicep`, the quickstart image list,
related foundation definitions, permissions, dependencies and tests as needed
so creation and later updates agree.
The workflow does not infer a new service's build or configuration from its
directory alone.

### Advanced alternative: reviewed app-image deployment

The following older workflows remain available for fine-grained control.
They are **not** the one-button infrastructure reconciliation described
above. First manually run **Build, test and security checks → Run workflow →
main** to produce their plan and image artifacts.

#### Quick guide: what do I run?

| What changed? | After the build succeeds |
| --- | --- |
| Documentation only | If all apps are `unchanged` and bootstrap inputs are unchanged, there are no images or migrations to release. Review infrastructure separately. |
| One or more existing apps | Review the plan, then run **Deploy reviewed application plan** once. |
| Database migrations | Review compatibility, then run **Deploy reviewed application plan**. It runs the planned bootstrap before app updates. |
| New resources | Review and use **Preview or apply prototype infrastructure**. Then apply the app plan if existing apps need updating. |
| Apps, migrations and new resources together | Review dependencies; apply infrastructure in a safe order, generate a fresh plan, then apply it. |
| Changes to existing Azure resources | Use one-button reconciliation for existing stack-managed resources. For resources outside those stacks, plan a separate, resource-specific change; the new-resource workflow does not modify existing definitions. |

This is a guide, not an automatic compatibility check. A new app starts its
initial image as soon as its infrastructure is created; if it needs a database
migration first, split the change into stages so its prerequisites are ready.

### 1. Prepare and build

1. Make and test changes locally. Review dependencies between services,
   configuration, identities and database changes. Commit and push to `main`.
2. In GitHub open **Actions → Build, test and security checks → Run workflow**,
   select `main` and `all`, and start the run. Wait for all jobs to succeed. Open its **Summary** and
   find **Application deployment plan**. Each app says `deploy`, `unchanged`
   or `missing`, with a reason. The `all` build produces all eight images,
   including bootstrap. Digests and the
   plan are saved as artifacts. Pull requests run checks but do not publish
   images or create a release plan.
3. Check every row. The plan compares each app's recorded deployment commit,
   image digest and active revision with the target build. It considers project
   references and linked files, so it includes an earlier    image-input change that was built but never deployed. The plan does **not**
   detect app Bicep template or parameter changes. Review infrastructure
   changes separately: the reviewed-plan workflow releases selected images
   (and may run the planned bootstrap job), but does not reconcile app or
   foundation stacks. Use the one-button reconciliation for existing
   stack-managed infrastructure. The plan is not proof of schema compatibility
   or app health.
4. The first plan after local interactive creation or upgrading from the old workflow may
   say `deploy` for **all seven apps**: their previous images lack verified
   commit-and-digest markers. This conservative fallback can rebuild and
   update unchanged apps; review it before proceeding. After successful
   releases, later plans can identify unchanged apps. If the running image
   does not match the recorded marker, that app is also marked for review and
   deployment. A known divergent commit stops planning rather than silently
   rolling back.
   A `missing` app blocks applying the plan: create or repair its
   infrastructure, then generate and review a fresh plan. Never recreate
   resources containing data you need without a recovery plan.
   If the bootstrap has no verified commit-and-digest marker, its image is
   built conservatively and the plan runs it when applied.
5. If the registry or resource group is absent, the plan and image build are skipped:
   create the prototype first. To build **all eight** images (seven apps and
   the database-bootstrap job) for the current
   `main` commit, choose **Actions → Build, test and security checks → Run
   workflow → main**, select `all`, and run it. Do this after
   recreating the registry, or when an incremental run did not build the
   target you want. Builds and stored images incur charges.
   If metadata access fails, check the
   [registry permission](azure-on-demand-setup.md#check-registry-access-for-image-digests).
   To build just one existing app for **Deploy one prototype target**, select
   that app instead of `all`. Tests still run, and the resulting manifest has
   only that app; it does not contain a reviewed application plan or a database
   bootstrap image. Review shared dependencies, configuration and migrations
   before releasing it. Use `all` when a reviewed plan is needed.
6. Open the successful build run and copy its numeric run ID from the URL
   (`.../actions/runs/<run-id>`). The target must be listed in its manifest;
   an unchanged app may require an earlier successful build run or a full build.
   The plan and manifest are retained according to GitHub artifact retention settings.
   If it has expired or its digest was removed from ACR, run a new full build.
   A planned deployment requires a successful run for the **current** `main`
   commit, with both artifacts. The individual-app workflow can also use an
   earlier run, so review compatibility before choosing one.

### 2. Review and apply infrastructure only when required

Existing infrastructure changes and new services require code changes, not
just pressing a button. The narrowly scoped
[`infra/changes.bicep`](../infra/changes.bicep) starts empty. It is for **new
resources**, not the full create template. Reference existing resources using
`existing`; do not redeclare existing apps, databases or networks. Nested
deployments/modules are rejected. The workflow supplies `releaseCommit` as
the current commit; a new Container App can reference an image tag built for
that commit, but that initial tag is mutable and must be reviewed. Creation
of a new app starts its initial image; later releases use immutable digests.
Never put secrets in the template or preview output.

1. Add and review the new resource definition in `infra/changes.bicep`. Also
   update `infra/main.bicep` or its modules and quickstart for full
   recreation, the explicit deletion allowlist and tests. For a new app,
   add it to the app service list and project/image mapping in
   `infra/deployment/services.sh`, its release choice in
   `.github/workflows/prototype-release.yml`, and any permissions, networking
   and configuration. The existing
   deployment identity may not be authorized to create new role assignments:
   ask an administrator to review the least-privilege setup, not broaden it
   automatically.
2. Commit to `main`, wait for the full build described above if an initial
   image is needed, then select **Actions → Preview or apply prototype
   infrastructure → Run workflow → main**. Choose **preview** and run it.
3. Open the run and review the listed resource IDs and change types, the
   committed Bicep and its compiled properties against your intended change.
   To inspect the compiled template locally, run
   `az bicep build --file infra/changes.bicep --stdout` from the repository root.
   The log lists IDs and types, not full property values. Independently review
   costs, identities, access, networking and effects on existing resources.
   Azure what-if is a prediction, not a guarantee: a new role assignment or
   resource can affect an existing service even when existing resources are
   not redeployed.
4. Only after review, copy the preview's run ID. Run **Preview or apply
   prototype infrastructure** again on `main`, choose **apply**, enter that
   preview run ID and start it. The workflow repeats what-if and requires the
   same commit, subscription, resource group, compiled template and preview
   result. A changed result requires a new preview and review. Apply is
   incremental and rejects predicted modifications, redeployments and
   unsupported or indeterminate changes. `Ignore` entries are allowed for
   unrelated resources, but what-if can also mark resources `Ignore` when
   expansion limits are reached; review for incomplete previews. Rerunning
   after creation may be rejected as `NoChange`.
5. Inspect the Azure resources and logs. A failed or partial apply is not
   automatically rolled back; inspect before retrying. Changing an **existing**
   resource is deliberately outside this workflow: plan and review a
   separate, resource-specific change and backup rather than applying the
   full create template as an isolated update.

### 3. Review database migrations

1. Review all four database migrations and historical notification-copy
   behaviour in the selected bootstrap commit. Back up data you need.
   Use expand-and-contract: the new schema must support both currently running
   and planned app versions. Neither tests nor the workflow prove this.
2. The application plan reports whether bootstrap inputs have changed or its
   baseline is unverified. In either case applying the plan runs the verified
   bootstrap image before updating apps. The first run after creation normally
   has an unverified baseline and runs bootstrap again.
3. If you need a separate run, use **Actions → Run prototype database
   bootstrap → Run workflow**, choose `main`, and enter a successful build run
   ID containing `database-bootstrap`. Afterwards generate and review a new
   application plan; the old plan is stale.
4. On failure or timeout,
   inspect the named Azure job execution and its logs. A timed-out execution
   may still be running; do not start another until its state is understood.
   Migrations may have partially applied and are not automatically reversed.
   Fix or recover before proceeding.

### 4. Deploy the reviewed app plan

For example, if the summary says `deploy` for Products API and Staff Web and
`unchanged` for the other five, the plan selects those two images for release,
not all seven. The outbox publisher appears as an application target in the
same plan. This workflow deploys selected app images; it does not apply
app-stack or shared-foundation changes. Use the one-button reconciliation when
you need to apply changes to existing managed infrastructure.

1. Review the plan, the proposed order and compatibility of the apps,
   configuration, database and infrastructure. Complete any necessary
   infrastructure work first. A clean deployment already creates the
   separate notification publisher and worker; no legacy cutover is needed.
2. In GitHub select **Actions → Deploy reviewed application plan → Run
   workflow**. Choose `main`, enter the build run ID, tick the review
   confirmation and select **Run workflow**.
3. Open the run and wait for success. It checks that the build and plan match
   current `main`, and that every app's recorded state and active revisions,
   along with the bootstrap job configuration, still match the reviewed plan.
   If bootstrap is planned, it runs and waits for success before app updates.
   It releases images for rows marked `deploy` in this order: Products API,
   Eligibility API, Mortgage API, Notifications Worker, Outbox Publisher,
   Customer Web, Staff Web. Unchanged images are not rebuilt or redeployed.
   This workflow does not reconcile per-app or shared-foundation stacks. If
   that order is not safe for your change, use the individual-app workflow
   below instead.
4. Inspect the updated Container Apps' revisions and logs. A release waits for
   the selected image to become the sole active revision; selected public web
   apps also receive a readiness check. Internal APIs and the worker still
   need manual verification. Test dependencies, staff sign-in, a fictional
   customer and staff submission, uploads and notifications as appropriate.
5. If the plan is stale, a new commit was pushed, or any app changed, run
   **Build, test and security checks → Run workflow → main** to generate a
   fresh plan, then review it. This manual run builds all relevant app and job images.
   A failed plan can leave earlier apps updated or a failed app partially
   updated; inspect revisions and logs before generating and applying a new plan.

#### Deploy one app or roll back

For finer control, use **Actions → Deploy one prototype target → Run
workflow → main**, enter a successful build run ID, select the app, and
leave **allow rollback** off for a normal forward release. This workflow does
not require or apply the plan.

To roll back, first confirm the old image still exists and is compatible
   with the **current** schema and other services. Select its successful build
   run, target, and explicitly enable **allow rollback**. A failed readiness
   check can happen *after* Azure accepted an update; it does not roll back
   automatically and its commit tag may still show the previous release.
   Inspect the actual revision and image before deciding what to do. Database
   migrations are never reversed by an image rollback.

GitHub prevents overlapping running workflows in the shared concurrency
group, but a newer queued run can replace an older pending one. Check every
run's status. An independently started interactive quickstart is not covered
by that lock; never run it concurrently with these workflows.

### After deleting the resource group

The on-demand workflow fails if the group or retained identities are missing;
recreating an empty group alone is not enough. Deleting the group also removes
its Azure role assignments and permanently deletes its data. Entra app
registrations and GitHub configuration are outside the group and normally
remain. From the repository root, sign in to the correct Azure subscription
and GitHub repository, then run:

```bash
az login
az account set --subscription "<subscription-id>"
gh auth login --hostname github.com
bash infra/recover-prototype.sh
```

The script requires the existing GitHub deployment app, OIDC credential,
repository settings and secrets. If the group is missing, it recreates it; if
it exists, confirm that it is the dedicated prototype group before allowing
the quickstart to reconcile it. This also supports retries after a deployment
or finalization failure. The script restores the group-scoped permissions for
the new managed identity IDs, reapplies the notification permissions and
initializes deployment-stack ownership. Have the staff secret, both service
API keys and `DEPLOYMENT_FINGERPRINT_KEY` available from your password
manager. GitHub does not reveal saved secret values. It requires an Azure
administrator for resource creation and role assignments; it does not grant
GitHub subscription-wide privileges.

If the Entra app registrations or GitHub configuration are also missing, use
the separate [fresh bootstrap path](azure-setup-from-scratch.md#first-setup-when-the-entra-and-github-setup-is-also-missing)
instead. That creates new registrations and secrets and requires the
appropriate Entra admin consent. Do not use fresh bootstrap just because the
resource group was deleted; it will refuse to duplicate existing app
registrations.

Both paths can incur charges and leave partial resources after a failure.
Fresh bootstrap does not resume a failure during Entra app creation or GitHub
identity setup; inspect the tenant, group and repository before any retry.
Once all GitHub settings and secrets have been saved, use the recovery script
to retry Azure deployment or finalization instead of rerunning fresh
bootstrap. Review the subscription, resource names and any existing Azure
state before proceeding. Test customer access and staff sign-in after
recovery. The quickstart builds images and runs the database bootstrap; old
build artifacts may refer to the registry that was deleted.

GitHub serializes workflow deployments, but cannot serialize a local recovery
or bootstrap run. Avoid running them against the same group simultaneously.
These scripts and full recreation paths have not yet been tested against live
Azure and GitHub.

## When finished

For routine use, follow [Delete when finished](#delete-when-finished) to
remove recognized resources and retain the group and identities.

**Alternative: delete the entire resource group.** Choose this only if you
accept losing all its resources and data, including identities and group
permissions, and are prepared to repeat
[recreation](#after-deleting-the-resource-group). In Azure Portal:

1. Open **Resource groups**, select the correct subscription and group, and
   inspect everything inside it. Stop if anything must be retained.
2. Select **Delete resource group**, enter the group name to confirm, and
   select **Delete**. This cannot be undone.
3. Wait until it is no longer listed. Check subscription-level Cost Management
   for other resources, soft-deleted data and delayed charges. Entra app
   registrations and subscription budgets are not deleted with the group.

Alternatively, an experienced Azure CLI user can check the selected
subscription and group and then delete that exact group:

```bash
az account show --output table
az group show --name "<resource-group>" --output table
az group delete --name "<resource-group>"
az group exists --name "<resource-group>"
```

Confirm the deletion prompt only after verifying the group. The final command
should return `false` once deletion has completed.

There is no supported whole-environment pause or reliable cost-estimation
script. Use the documented delete workflow to remove prototype resources, and
check subscription-level Cost Management for actual charges.
