// Bicep describes the desired Azure resources; Azure creates or updates them when
// the deployment scripts submit this file. It is not a sequence of shell commands.
// The scripts deploy the foundation, bootstrap job and apps in separate phases.
// See ../docs/azure-advanced-deployment.md before deploying: resources cost money,
// the worker has not yet been validated in Azure, and a budget does not cap costs.
// All resources below belong to the resource group selected by the deployment.
// Reading this file: param is an input, var is a reusable value, resource is an
// Azure object, module calls another Bicep file, and output returns a value.
// @description and other @ decorators document or validate inputs. A resource's
// quoted type includes its Azure API version. Its properties configure the
// object; parent and scope locate it, and dependsOn controls creation ordering.
// An "if" condition skips a declaration when false; ! asserts a conditional
// resource exists where the condition makes it safe to read.
// Deploys this template at resource-group scope.
targetScope = 'resourceGroup'

// Where resources are created; use the resource group's region unless overridden.
@description('Azure region for the deployment.')
// Azure region in which resources are deployed.
param location string = resourceGroup().location

// The registry stores the container images; Azure requires this name to be globally
// unique. The decorators enforce the permitted length, not global uniqueness.
@description('Globally unique, lowercase Azure Container Registry name.')
@minLength(5)
@maxLength(50)
// Globally unique registry name for workload images.
param containerRegistryName string

// Names the shared environment hosting web apps, APIs, workers and the bootstrap job.
@description('Name of the shared Container Apps environment.')
// Name of the shared Container Apps environment.
param containerAppEnvironmentName string

// Names the logical SQL server that contains all four separate databases.
@description('Globally unique Azure SQL logical server name.')
@minLength(1)
@maxLength(63)
// Globally unique name of the SQL logical server.
param sqlServerName string

// Names the private storage account for documents and web-app protection keys.
@description('Globally unique, lowercase storage account name for private mortgage document blobs.')
@minLength(3)
@maxLength(24)
// Globally unique storage account name for private blobs.
param documentStorageAccountName string

param documentAnalysisName string = '${documentStorageAccountName}-ai'
param documentTrainingStorageName string = '${take(documentStorageAccountName, 23)}${endsWith(documentStorageAccountName, 'z') ? 'y' : 'z'}'
param serviceBusNamespaceName string = 'mortgage-sb-${uniqueString(resourceGroup().id)}'

// Name used for the publicly reachable customer web app in Container Apps.
@description('Name of the customer mortgage web Container App.')
// Container App name for the customer web app.
param mortgagesWebAppName string

// Name used for the internal product-catalog API.
@description('Name of the Products API Container App.')
// Container App name for the Products API.
param productsApiAppName string

// Name used for the internal eligibility API.
@description('Name of the internal Eligibility API Container App.')
// Container App name for the Eligibility API.
param eligibilityApiAppName string

// Name used for the internal Mortgage API, which owns application data.
@description('Name of the internal Mortgage API Container App.')
// Container App name for the Mortgage API.
param mortgageApiAppName string

// Name used for the publicly reachable staff web app.
@description('Name of the staff web Container App.')
// Container App name for the staff web app.
param staffWebAppName string

param staffCustomDomains array = []
param customerCustomDomains array = []

// Identifies the existing Entra API registration, so apps can request API tokens.
@description('Application/client ID of the Mortgage API Entra app registration.')
// Entra application client ID identifying Mortgage API.
param mortgageApiClientId string

// Identifies the existing Entra staff registration used for staff sign-in.
@description('Application/client ID of the staff web Entra app registration.')
// Entra application client ID identifying the staff web app.
param staffClientId string

// Staff sign-in uses this secret value. Supply it securely, never in source control;
// @secure prevents Azure from displaying it as an ordinary deployment parameter.
@description('Client secret value for the staff web Entra app registration.')
@secure()
// Entra client secret used by the staff web app.
param staffClientSecret string

@secure()
@description('Optional operator key for customer dependency checks; leave empty to disable them.')
param operatorHealthKey string = ''
param customerIdentityTenantId string = ''
param demoCustomerObjectId string = ''
param customerIdentityClientId string = ''
param customerIdentityInstance string = ''
@secure()
param customerIdentityClientSecret string = ''

@allowed(['simulation', 'resend'])
param notificationsMode string = 'simulation'
param resendKeyVaultSecretUri string = ''
param resendFrom string = ''
@secure()
param resendRecipient string = ''
@minValue(1)
@maxValue(100)
param resendDailyLimit int = 10

// Selects which built images Container Apps runs; quickstart defaults to latest.
@description('Image tag produced by the pipeline.')
// Image tag used when an immutable image reference is not supplied.
param imageTag string = 'latest'
param imageRefs object = {}

// The directory object ID, not application client ID, allowed to push images.
@description('Object ID of the user or service principal granted AcrPush.')
// Directory object ID granted permission to push images.
param pipelinePrincipalId string

// Tells Azure whether the push principal is a person or application identity.
@allowed(['User', 'ServicePrincipal'])
@description('Directory principal type of the identity granted AcrPush.')
// Directory principal type of the image push identity.
param pipelinePrincipalType string = 'ServicePrincipal'

// Include creation-only SQL administrator settings for a new server. The
// quickstart sets false for an existing server to avoid reapplying those settings.
@description('Set to true only when creating a new SQL server; false when redeploying an existing server.')
// Controls whether creation-only SQL administrator settings are supplied.
param createSqlServer bool = true

// Shared secret for Mortgage-to-Products calls; both apps must receive the same
// value. Supply it securely, not in a committed parameters file.
@description('Random API key shared by the internal Products API and its callers. Supply securely.')
@secure()
// Shared secret used to authenticate calls to Products API.
param productServiceApiKey string

// Separate shared secret for Mortgage-to-Eligibility calls; keep it distinct
// from the Products key and supply it securely.
@description('Random API key shared by the internal Eligibility API and Mortgage API.')
@secure()
// Shared secret used to authenticate calls to Eligibility API.
param eligibilityServiceApiKey string

// The scripts set this after images and database preparation are ready; false
// allows the foundation to be deployed without starting application containers.
@description('Deploy the application Container Apps after their images have been pushed.')
// Controls deployment of the Container Apps workloads.
param deployApps bool = true

// Enables the manually started SQL preparation job in its own deployment phase.
@description('Deploy the manual database bootstrap job after its image has been pushed.')
// Controls deployment of the database bootstrap job.
param deployBootstrap bool = false

// A nonempty address enables a paid alert after apps are deployed. Clearing it
// in an incremental deployment does not delete an alert that already exists.
@description('Optional email for the paid Azure Monitor 5xx log alert; leave empty to disable it.')
// Optional recipient for the server-error alert.
param alertEmail string = ''

// Optional external trace collector. An empty value leaves export disabled;
// an operator supplies and trusts the collector separately.
@description('Optional trusted OTLP collector endpoint for sampled traces; leave empty to disable export. Do not include credentials.')
// Optional endpoint receiving OpenTelemetry exports.
param otlpEndpoint string = ''

// Match the trace transport to the collector; Azure accepts only these choices.
@allowed(['grpc', 'http/protobuf'])
@description('OTLP transport protocol used when trace export is enabled.')
// Transport protocol used for OpenTelemetry exports.
param otlpProtocol string = 'grpc'

// ============================================================================
// DEPLOYMENT MODE PARAMETERS
// ============================================================================
// Controls web/API replica scaling and warm-mode health probes.
// Initial deployment selects the mode; later reconciliation reads its saved
// resource-group tag. See docs/deployment-modes.md for operating guidance.
// ============================================================================

@allowed(['cold', 'warm'])
@description('Deployment mode: "cold" allows web/API apps to scale to 0; "warm" keeps a minimum of 1 replica.')
param deploymentMode string = 'cold'

@description('Enable readiness probes for warm deployments; disabled for cold deployments. Readiness probe checks /health/ready endpoint every 10 seconds.')
param enableHealthChecks bool = true

@description('Enable liveness probes for warm deployments; disabled for cold deployments. Liveness probe checks /health/live endpoint every 30 seconds.')
param enableLivenessChecks bool = true

// Deploy shared networking, data services, identities, registry and monitoring
// first; the outputs below are passed to the app modules.
module foundation './foundation.bicep' = {
  // Identifies this Azure resource within its deployment scope.
  name: 'mortgage-foundation-deployment'
  // Passes inputs to the nested deployment.
  params: {
    // Sets the Azure region for this deployment.
    location: location
    // Passes globally unique registry name for workload images.
    containerRegistryName: containerRegistryName
    // Passes name of the shared Container Apps environment.
    containerAppEnvironmentName: containerAppEnvironmentName
    // Passes globally unique name of the SQL logical server.
    sqlServerName: sqlServerName
    // Passes globally unique storage account name for private blobs.
    documentStorageAccountName: documentStorageAccountName
    documentAnalysisName: documentAnalysisName
    documentTrainingStorageName: documentTrainingStorageName
    serviceBusNamespaceName: serviceBusNamespaceName
    // Passes directory object ID granted permission to push images.
    pipelinePrincipalId: pipelinePrincipalId
    // Passes directory principal type of the image push identity.
    pipelinePrincipalType: pipelinePrincipalType
    // Passes controls whether creation-only SQL administrator settings are supplied.
    createSqlServer: createSqlServer
    // Passes controls deployment of optional monitoring alerts.
    deployAlerts: deployApps
    // Passes optional recipient for the server-error alert.
    alertEmail: alertEmail
  }
}

// When requested, define a manually triggered job in the shared Container Apps
// environment. The job has no ingress and is not publicly reachable.
// It uses the pull identity for its image and the SQL admin identity to create
// users, migrate all four databases and copy historical simulation records.
// The deployment script starts and waits for it; declaring the job alone does
// not run it. Its arguments identify the intended runtime managed identities.
module databaseBootstrap './apps/database-bootstrap.bicep' = if (deployBootstrap) {
  // Identifies this Azure resource within its deployment scope.
  name: 'database-bootstrap-deployment'
  // Passes inputs to the nested deployment.
  params: {
    // Passes registry hostname used to pull workload images.
    registryServer: foundation.outputs.registryServer
    // Passes managed identity resource ID used to pull private images.
    pullIdentityId: foundation.outputs.imagePullIdentityId
    // Passes resource ID of the shared Container Apps environment.
    environmentId: foundation.outputs.environmentId
    // Passes client ID of the managed identity used by the Mortgage API.
    mortgagesIdentityClientId: foundation.outputs.mortgagesIdentityClientId
    // Passes client ID of the managed identity used by the Products API.
    productsIdentityClientId: foundation.outputs.productsIdentityClientId
    // Passes client ID of the managed identity used by the customer sessions.
    customerSessionsIdentityClientId: foundation.outputs.customerSessionsIdentityClientId
    // Passes client ID of the managed identity used by the notification worker.
    notificationsIdentityClientId: foundation.outputs.notificationsIdentityClientId
    // Passes client ID of the managed identity used by the outbox publisher.
    outboxPublisherIdentityClientId: foundation.outputs.outboxPublisherIdentityClientId
    // Passes client ID of the managed identity used by the database bootstrap job.
    bootstrapIdentityClientId: foundation.outputs.bootstrapIdentityClientId
    // Passes sQL server hostname used by database clients.
    sqlServerFqdn: foundation.outputs.sqlServerFqdn
    // Passes name of the managed identity used by the Mortgage API.
    mortgagesIdentityName: foundation.outputs.mortgagesIdentityName
    // Passes name of the managed identity used by the Products API.
    productsIdentityName: foundation.outputs.productsIdentityName
    // Passes name of the managed identity used by the customer sessions.
    customerSessionsIdentityName: foundation.outputs.customerSessionsIdentityName
    // Passes name of the managed identity used by the notification worker.
    notificationsIdentityName: foundation.outputs.notificationsIdentityName
    // Passes name of the managed identity used by the outbox publisher.
    outboxPublisherIdentityName: foundation.outputs.outboxPublisherIdentityName
    // Passes resource ID of the managed identity used by the database bootstrap job.
    bootstrapIdentityId: foundation.outputs.bootstrapIdentityId
    // Passes shared environment name used to derive the job name.
    environmentName: containerAppEnvironmentName
    // Passes image tag used when an immutable image reference is not supplied.
    imageTag: imageTag
    imageRef: imageRefs[?'database-bootstrap'] ?? ''
    // Passes shared metadata applied to deployed resources.
    appTags: foundation.outputs.tags
    // Sets the Azure region for this deployment.
    location: location
  }
}

// Run an event-driven worker for the transactional outbox. It receives scoped
// SQL outbox, wake-up receiver and notification sender permissions.
module outboxPublisher './apps/outbox-publisher.bicep' = if (deployApps) {
  // Identifies this Azure resource within its deployment scope.
  name: 'outbox-publisher-deployment'
  // Passes inputs to the nested deployment.
  params: {
    // Passes registry hostname used to pull workload images.
    registryServer: foundation.outputs.registryServer
    // Passes managed identity resource ID used to pull private images.
    pullIdentityId: foundation.outputs.imagePullIdentityId
    // Passes resource ID of the shared Container Apps environment.
    environmentId: foundation.outputs.environmentId
    // Passes client ID of the managed identity used by the outbox publisher.
    outboxPublisherIdentityClientId: foundation.outputs.outboxPublisherIdentityClientId
    // Passes resource ID of the managed identity used by the outbox publisher.
    outboxPublisherIdentityId: foundation.outputs.outboxPublisherIdentityId
    // Passes sQL server hostname used by database clients.
    sqlServerFqdn: foundation.outputs.sqlServerFqdn
    // Passes service Bus namespace hostname used by messaging clients.
    serviceBusFqdn: foundation.outputs.serviceBusFqdn
    // Passes the Service Bus namespace name for the publisher scaler.
    serviceBusName: foundation.outputs.serviceBusName
    // Passes the scaler identity, which is not exposed to the container.
    notificationsScalerIdentityId: foundation.outputs.notificationsScalerIdentityId
    // Passes queue name used for submission notifications.
    serviceBusQueueName: foundation.outputs.serviceBusQueueName
    // Passes image tag used when an immutable image reference is not supplied.
    imageTag: imageTag
    imageRef: imageRefs[?'outbox-publisher'] ?? ''
    // Passes shared metadata applied to deployed resources.
    appTags: foundation.outputs.tags
    // Sets the Azure region for this deployment.
    location: location
  }
}

// Run the separate queue consumer without HTTP ingress. The worker identity
// receives messages and writes notifications to its own SQL database.
// Email remains opt-in. The separate scaler identity has namespace-scoped Data Owner access
// and lifecycle None keeps it unavailable to the container. KEDA is configured
// for 0-1 replicas and one queued message; actual Azure behavior is unverified.
module notificationsWorker './apps/notifications-worker.bicep' = if (deployApps) {
  // Identifies this Azure resource within its deployment scope.
  name: 'notifications-worker-deployment'
  // Passes inputs to the nested deployment.
  params: {
    // Passes registry hostname used to pull workload images.
    registryServer: foundation.outputs.registryServer
    // Passes managed identity resource ID used to pull private images.
    pullIdentityId: foundation.outputs.imagePullIdentityId
    // Passes resource ID of the shared Container Apps environment.
    environmentId: foundation.outputs.environmentId
    // Passes client ID of the managed identity used by the notification worker.
    notificationsIdentityClientId: foundation.outputs.notificationsIdentityClientId
    // Passes sQL server hostname used by database clients.
    sqlServerFqdn: foundation.outputs.sqlServerFqdn
    // Passes service Bus namespace hostname used by messaging clients.
    serviceBusFqdn: foundation.outputs.serviceBusFqdn
    // Passes service Bus namespace name used by the scaler.
    serviceBusName: foundation.outputs.serviceBusName
    // Passes queue name used for submission notifications.
    serviceBusQueueName: foundation.outputs.serviceBusQueueName
    // Passes resource ID of the managed identity used by the notification scaler.
    notificationsScalerIdentityId: foundation.outputs.notificationsScalerIdentityId
    // Passes resource ID of the managed identity used by the notification worker.
    notificationsIdentityId: foundation.outputs.notificationsIdentityId
    notificationsMode: notificationsMode
    resendKeyVaultSecretUri: resendKeyVaultSecretUri
    resendFrom: resendFrom
    resendRecipient: resendRecipient
    resendDailyLimit: resendDailyLimit
    // Passes image tag used when an immutable image reference is not supplied.
    imageTag: imageTag
    imageRef: imageRefs[?'notifications-worker'] ?? ''
    // Passes shared metadata applied to deployed resources.
    appTags: foundation.outputs.tags
    // Sets the Azure region for this deployment.
    location: location
  }
}

// Run the Products API in the shared environment with internal-only app
// ingress; the web apps and other APIs can call it inside the environment.
module productsApi './apps/products-api.bicep' = if (deployApps) {
  // Identifies this Azure resource within its deployment scope.
  name: 'products-api-deployment'
  // Passes inputs to the nested deployment.
  params: {
    // Passes registry hostname used to pull workload images.
    registryServer: foundation.outputs.registryServer
    // Passes managed identity resource ID used to pull private images.
    pullIdentityId: foundation.outputs.imagePullIdentityId
    // Passes resource ID of the shared Container Apps environment.
    environmentId: foundation.outputs.environmentId
    // Passes client ID of the managed identity used by the Products API.
    productsIdentityClientId: foundation.outputs.productsIdentityClientId
    // Passes sQL server hostname used by database clients.
    sqlServerFqdn: foundation.outputs.sqlServerFqdn
    // Passes resource ID of the managed identity used by the Products API.
    productsIdentityId: foundation.outputs.productsIdentityId
    // Passes name assigned to this Container App.
    appName: productsApiAppName
    // Passes shared secret used to authenticate calls to Products API.
    productServiceApiKey: productServiceApiKey
    // Passes optional endpoint receiving OpenTelemetry exports.
    otlpEndpoint: otlpEndpoint
    // Passes transport protocol used for OpenTelemetry exports.
    otlpProtocol: otlpProtocol
    // Passes image tag used when an immutable image reference is not supplied.
    imageTag: imageTag
    imageRef: imageRefs[?'products-api'] ?? ''
    // Passes shared metadata applied to deployed resources.
    appTags: foundation.outputs.tags
    // Sets the Azure region for this deployment.
    location: location
    // Passes deployment mode: 'cold' (scale to 0) or 'warm' (minimum 1 replica)
    deploymentMode: deploymentMode
    // Passes whether to enable health checks for warm deployments
    enableHealthChecks: enableHealthChecks
    // Passes whether to enable liveness checks for warm deployments
    enableLivenessChecks: enableLivenessChecks
  }
}

// Run the stateless Eligibility API in the shared environment with internal
// app ingress; it has no SQL database.
module eligibilityApi './apps/eligibility-api.bicep' = if (deployApps) {
  // Identifies this Azure resource within its deployment scope.
  name: 'eligibility-api-deployment'
  // Passes inputs to the nested deployment.
  params: {
    // Identifies this Azure resource within its deployment scope.
    name: eligibilityApiAppName
    // Sets the Azure region for this deployment.
    location: location
    // Passes resource ID of the shared Container Apps environment.
    environmentId: foundation.outputs.environmentId
    // Passes managed identity resource ID used to pull private images.
    pullIdentityId: foundation.outputs.imagePullIdentityId
    // Passes registry hostname used to pull workload images.
    registryServer: foundation.outputs.registryServer
    // Passes image tag used when an immutable image reference is not supplied.
    imageTag: imageTag
    imageRef: imageRefs[?'eligibility-api'] ?? ''
    // Passes metadata applied to deployed resources.
    tags: foundation.outputs.tags
    // Passes optional endpoint receiving OpenTelemetry exports.
    otlpEndpoint: otlpEndpoint
    // Passes transport protocol used for OpenTelemetry exports.
    otlpProtocol: otlpProtocol
    // Passes shared secret used to authenticate calls to Eligibility API.
    eligibilityServiceApiKey: eligibilityServiceApiKey
    // Passes deployment mode: 'cold' (scale to 0) or 'warm' (minimum 1 replica)
    deploymentMode: deploymentMode
    // Passes whether to enable health checks for warm deployments
    enableHealthChecks: enableHealthChecks
    // Passes whether to enable liveness checks for warm deployments
    enableLivenessChecks: enableLivenessChecks
  }
}

// Run the Mortgage API in the shared environment with internal app ingress. It
// retains private SQL and Blob access, Entra token settings, and other API URLs
// and keys.
module mortgageApi './apps/mortgage-api.bicep' = if (deployApps) {
  // Identifies this Azure resource within its deployment scope.
  name: 'mortgage-api-deployment'
  // Passes inputs to the nested deployment.
  params: {
    // Passes registry hostname used to pull workload images.
    registryServer: foundation.outputs.registryServer
    // Passes managed identity resource ID used to pull private images.
    pullIdentityId: foundation.outputs.imagePullIdentityId
    // Passes resource ID of the shared Container Apps environment.
    environmentId: foundation.outputs.environmentId
    // Passes client ID of the managed identity used by the Mortgage API.
    mortgagesIdentityClientId: foundation.outputs.mortgagesIdentityClientId
    // Passes client ID of the managed identity used by the customer sessions.
    customerSessionsIdentityClientId: foundation.outputs.customerSessionsIdentityClientId
    // Passes sQL server hostname used by database clients.
    sqlServerFqdn: foundation.outputs.sqlServerFqdn
    // Passes the Service Bus namespace used to signal the publisher.
    serviceBusFqdn: foundation.outputs.serviceBusFqdn
    // Passes internal Products API hostname used by Mortgage API.
    productsApiFqdn: productsApi!.outputs.fqdn
    // Passes internal Eligibility API hostname used by Mortgage API.
    eligibilityApiFqdn: eligibilityApi!.outputs.fqdn
    // Passes resource ID of the managed identity used by the Mortgage API.
    mortgagesIdentityId: foundation.outputs.mortgagesIdentityId
    // Passes storage account name used to construct blob endpoints.
    storageName: foundation.outputs.storageName
    documentAnalysisEndpoint: 'https://${documentAnalysisName}.cognitiveservices.azure.com/'
    // Passes name assigned to this Container App.
    appName: mortgageApiAppName
    // Passes entra application client ID identifying Mortgage API.
    mortgageApiClientId: mortgageApiClientId
    customerIdentityTenantId: customerIdentityTenantId
    demoCustomerObjectId: demoCustomerObjectId
    // Passes entra application client ID identifying the staff web app.
    staffClientId: staffClientId
    // Passes shared secret used to authenticate calls to Products API.
    productServiceApiKey: productServiceApiKey
    // Passes shared secret used to authenticate calls to Eligibility API.
    eligibilityServiceApiKey: eligibilityServiceApiKey
    // Passes optional endpoint receiving OpenTelemetry exports.
    otlpEndpoint: otlpEndpoint
    // Passes transport protocol used for OpenTelemetry exports.
    otlpProtocol: otlpProtocol
    // Passes image tag used when an immutable image reference is not supplied.
    imageTag: imageTag
    imageRef: imageRefs[?'mortgage-api'] ?? ''
    // Passes shared metadata applied to deployed resources.
    appTags: foundation.outputs.tags
    // Sets the Azure region for this deployment.
    location: location
    // Passes deployment mode: 'cold' (scale to 0) or 'warm' (minimum 1 replica)
    deploymentMode: deploymentMode
    // Passes whether to enable health checks for warm deployments
    enableHealthChecks: enableHealthChecks
    // Passes whether to enable liveness checks for warm deployments
    enableLivenessChecks: enableLivenessChecks
  }
}

// Expose staff web publicly over HTTPS. Entra sign-in and delegated API tokens
// still protect staff operations; its secret is stored as a Container Apps
// secret and its managed identity accesses only the staff key container.
module staffWeb './apps/staff-web.bicep' = if (deployApps) {
  // Identifies this Azure resource within its deployment scope.
  name: 'staff-web-deployment'
  // Passes inputs to the nested deployment.
  params: {
    // Passes registry hostname used to pull workload images.
    registryServer: foundation.outputs.registryServer
    // Passes managed identity resource ID used to pull private images.
    pullIdentityId: foundation.outputs.imagePullIdentityId
    // Passes resource ID of the shared Container Apps environment.
    environmentId: foundation.outputs.environmentId
    // Passes internal Mortgage API hostname used by callers.
    mortgageApiFqdn: mortgageApi!.outputs.fqdn
    customerWebFqdn: mortgagesWeb!.outputs.fqdn
    operatorHealthKey: operatorHealthKey
    // Passes resource ID of the managed identity used by the staff web app.
    staffIdentityId: foundation.outputs.staffIdentityId
    // Passes client ID of the managed identity used by the staff web app.
    staffIdentityClientId: foundation.outputs.staffIdentityClientId
    // Passes storage account name used to construct blob endpoints.
    storageName: foundation.outputs.storageName
    // Passes name assigned to this Container App.
    appName: staffWebAppName
    customDomains: staffCustomDomains
    // Passes entra application client ID identifying Mortgage API.
    mortgageApiClientId: mortgageApiClientId
    // Passes entra application client ID identifying the staff web app.
    staffClientId: staffClientId
    // Passes entra client secret used by the staff web app.
    staffClientSecret: staffClientSecret
    // Passes optional endpoint receiving OpenTelemetry exports.
    otlpEndpoint: otlpEndpoint
    // Passes transport protocol used for OpenTelemetry exports.
    otlpProtocol: otlpProtocol
    // Passes image tag used when an immutable image reference is not supplied.
    imageTag: imageTag
    imageRef: imageRefs[?'staff-web'] ?? ''
    // Passes shared metadata applied to deployed resources.
    appTags: foundation.outputs.tags
    // Sets the Azure region for this deployment.
    location: location
    // Passes deployment mode: 'cold' (scale to 0) or 'warm' (minimum 1 replica)
    deploymentMode: deploymentMode
    // Passes whether to enable health checks for warm deployments
    enableHealthChecks: enableHealthChecks
    // Passes whether to enable liveness checks for warm deployments
    enableLivenessChecks: enableLivenessChecks
  }
}

// Expose the customer web app publicly over HTTPS. Its managed identity obtains
// API tokens and accesses its separate session database and protection keys;
// the web app does not directly access mortgage application data in SQL.
module mortgagesWeb './apps/mortgages-web.bicep' = if (deployApps) {
  // Identifies this Azure resource within its deployment scope.
  name: 'mortgages-web-deployment'
  // Passes inputs to the nested deployment.
  params: {
    // Passes registry hostname used to pull workload images.
    registryServer: foundation.outputs.registryServer
    // Passes managed identity resource ID used to pull private images.
    pullIdentityId: foundation.outputs.imagePullIdentityId
    // Passes resource ID of the shared Container Apps environment.
    environmentId: foundation.outputs.environmentId
    // Passes client ID of the managed identity used by the customer sessions.
    customerSessionsIdentityClientId: foundation.outputs.customerSessionsIdentityClientId
    // Passes sQL server hostname used by database clients.
    sqlServerFqdn: foundation.outputs.sqlServerFqdn
    // Passes internal Mortgage API hostname used by callers.
    mortgageApiFqdn: mortgageApi!.outputs.fqdn
    // Passes resource ID of the managed identity used by the customer sessions.
    customerSessionsIdentityId: foundation.outputs.customerSessionsIdentityId
    // Passes storage account name used to construct blob endpoints.
    storageName: foundation.outputs.storageName
    // Passes name assigned to this Container App.
    appName: mortgagesWebAppName
    customDomains: customerCustomDomains
    // Passes entra application client ID identifying Mortgage API.
    mortgageApiClientId: mortgageApiClientId
    operatorHealthKey: operatorHealthKey
    customerIdentityTenantId: customerIdentityTenantId
    customerIdentityClientId: customerIdentityClientId
    customerIdentityInstance: customerIdentityInstance
    customerIdentityClientSecret: customerIdentityClientSecret
    // Passes optional endpoint receiving OpenTelemetry exports.
    otlpEndpoint: otlpEndpoint
    // Passes transport protocol used for OpenTelemetry exports.
    otlpProtocol: otlpProtocol
    // Passes image tag used when an immutable image reference is not supplied.
    imageTag: imageTag
    imageRef: imageRefs[?'mortgages-web'] ?? ''
    // Passes shared metadata applied to deployed resources.
    appTags: foundation.outputs.tags
    // Sets the Azure region for this deployment.
    location: location
    // Passes deployment mode: 'cold' (scale to 0) or 'warm' (minimum 1 replica)
    deploymentMode: deploymentMode
    // Passes whether to enable health checks for warm deployments
    enableHealthChecks: enableHealthChecks
    // Passes whether to enable liveness checks for warm deployments
    enableLivenessChecks: enableLivenessChecks
  }
}

// Outputs return identifiers to the deployment scripts; they do not themselves
// deploy anything. Conditional app/job outputs are empty in earlier phases.
// The registry host lets scripts build and refer to images.
// Returns the deployment’s registry login server for downstream use.
output registryLoginServer string = foundation.outputs.registryServer
// The customer URL is displayed for browser checks after app deployment.
// Returns the deployment’s mortgages web url for downstream use.
output mortgagesWebUrl string = deployApps ? 'https://${mortgagesWeb!.outputs.fqdn}' : ''
// The internal Products URL identifies the service inside the environment.
// Returns the deployment’s products api internal url for downstream use.
output productsApiInternalUrl string = deployApps ? 'https://${productsApi!.outputs.fqdn}' : ''
// The internal Mortgage URL identifies the service inside the environment.
// Returns the deployment’s mortgage api internal url for downstream use.
output mortgageApiInternalUrl string = deployApps ? 'https://${mortgageApi!.outputs.fqdn}' : ''
// The staff URL is used for browser checks and Entra callback configuration.
// Returns the deployment’s staff web url for downstream use.
output staffWebUrl string = deployApps ? 'https://${staffWeb!.outputs.fqdn}' : ''
// The SQL host lets operators and scripts identify the logical server.
// Returns the deployment’s database server name for downstream use.
output databaseServerName string = foundation.outputs.sqlServerFqdn
// The job name lets the script start and monitor database preparation.
// Returns the deployment’s database bootstrap job name for downstream use.
output databaseBootstrapJobName string = deployBootstrap ? databaseBootstrap!.outputs.jobName : ''
// The app name identifies the event-driven outbox publisher.
// Returns the deployment’s outbox publisher app name for downstream use.
output outboxPublisherAppName string = deployApps ? outboxPublisher!.outputs.appName : ''
// The Mortgage identity name identifies the runtime identity to scripts.
// Returns the name of the managed identity used by the Mortgage API.
output mortgagesIdentityName string = foundation.outputs.mortgagesIdentityName
// The publisher's retained identity is provisioned alongside the foundation.
// Returns the name of the managed identity used by the outbox publisher.
output outboxPublisherIdentityName string = foundation.outputs.outboxPublisherIdentityName
// Its client ID selects the identity when requesting managed-identity tokens.
// Returns the client ID of the managed identity used by the Mortgage API.
output mortgagesIdentityClientId string = foundation.outputs.mortgagesIdentityClientId
// The publisher uses this client ID to request SQL and Service Bus tokens.
// Returns the client ID of the managed identity used by the outbox publisher.
output outboxPublisherIdentityClientId string = foundation.outputs.outboxPublisherIdentityClientId
// Its principal/object ID identifies it in Azure role assignments.
// Returns the deployment’s mortgages identity principal id for downstream use.
output mortgagesIdentityPrincipalId string = foundation.outputs.mortgagesIdentityPrincipalId
// The queue resource ID lets the scripts verify or remove the old receiver role.
// Returns the deployment’s notification queue id for downstream use.
output notificationQueueId string = foundation.outputs.serviceBusQueueId
// The Products identity name identifies its runtime identity to scripts.
// Returns the name of the managed identity used by the Products API.
output productsIdentityName string = foundation.outputs.productsIdentityName
// Its client ID selects the identity for token requests.
// Returns the client ID of the managed identity used by the Products API.
output productsIdentityClientId string = foundation.outputs.productsIdentityClientId
// The customer identity name identifies the retained identity to scripts.
// Returns the name of the managed identity used by the customer sessions.
output customerSessionsIdentityName string = foundation.outputs.customerSessionsIdentityName
// Its client ID selects the identity for API and SQL token requests.
// Returns the client ID of the managed identity used by the customer sessions.
output customerSessionsIdentityClientId string = foundation.outputs.customerSessionsIdentityClientId
// Its principal/object ID identifies it when checking the Entra API role.
// Returns the deployment’s customer sessions identity principal id for downstream use.
output customerSessionsIdentityPrincipalId string = foundation.outputs.customerSessionsIdentityPrincipalId
