// Deploy the internal API that owns mortgage applications, audit data and
// document access. Shared infrastructure and its managed identities are
// provisioned by main.bicep; this module configures only the API Container App.
// Deploys this template at resource-group scope.
targetScope = 'resourceGroup'

// Registry host and pull identity let Container Apps fetch the private image without a password.
// Registry hostname used to pull workload images.
param registryServer string
// Managed identity resource ID used to pull private images.
param pullIdentityId string
// Shared Container Apps environment; this API uses internal app-level ingress.
// Resource ID of the shared Container Apps environment.
param environmentId string
// Client IDs select the API's SQL identity and the customer caller identity.
// Client ID of the managed identity used by the Mortgage API.
param mortgagesIdentityClientId string
// Client ID of the managed identity used by the customer sessions.
param customerSessionsIdentityClientId string
// Private SQL host and internal URLs for the Products and Eligibility APIs.
// SQL server hostname used by database clients.
param sqlServerFqdn string
// Service Bus namespace used for publisher wake-up signals.
param serviceBusFqdn string
// Internal Products API hostname used by Mortgage API.
param productsApiFqdn string
// Internal Eligibility API hostname used by Mortgage API.
param eligibilityApiFqdn string
// Resource ID attaches the API's own managed identity to the container.
// Resource ID of the managed identity used by the Mortgage API.
param mortgagesIdentityId string
// Storage account name used to form the private document Blob endpoint.
// Storage account name used to construct blob endpoints.
param storageName string
param documentAnalysisEndpoint string = 'https://${storageName}-ai.cognitiveservices.azure.com/'
param documentClassifierId string = 'mortgage-prototype-v1'
// Container App resource name and Entra API/staff app client IDs used for token validation.
// Name assigned to this Container App.
param appName string
// Entra application client ID identifying Mortgage API.
param mortgageApiClientId string
// Entra application client ID identifying the staff web app.
param staffClientId string
param customerIdentityTenantId string = ''
param demoCustomerObjectId string = ''
// These secure keys must match the corresponding downstream APIs.
@secure()
// Shared secret used to authenticate calls to Products API.
param productServiceApiKey string
@secure()
// Shared secret used to authenticate calls to Eligibility API.
param eligibilityServiceApiKey string
// Optional trace collector settings; empty endpoint disables export.
// Optional endpoint receiving OpenTelemetry exports.
param otlpEndpoint string
// Transport protocol used for OpenTelemetry exports.
param otlpProtocol string
// Use imageTag for ordinary deployments, or imageRef for an immutable digest.
// Image tag used when an immutable image reference is not supplied.
param imageTag string
// Optional immutable image reference overriding the tagged image.
param imageRef string = ''
// Common ownership and application tags, plus the Azure region for this app.
// Shared metadata applied to deployed resources.
param appTags object
// Azure region in which resources are deployed.
param location string

// ============================================================================
// DEPLOYMENT MODE PARAMETERS (Cold vs. Warm)
// ============================================================================
// See main.bicep for detailed explanation of cold/warm deployment modes.
// These parameters are passed down from main.bicep to control scaling and
// health checks for this individual app.
//
// COLD MODE (deploymentMode='cold'):
//   - minReplicas: 0 (scales down when idle)
//   - maxReplicas: 2 (APIs), 1 (web apps)
//   - Health checks: Disabled
//   - Cost: Minimal
//   - Use for: Development, cost-conscious deployments
//
// WARM MODE (deploymentMode='warm'):
//   - minReplicas: 1 (always at least 1 running)
//   - maxReplicas: 3 (APIs), 2 (web apps)
//   - Health checks: Enabled (readiness & liveness probes)
//   - Cost: Higher but predictable
//   - Use for: Demos, staging, testing, production
// ============================================================================
param deploymentMode string = 'cold'
param enableHealthChecks bool = true
param enableLivenessChecks bool = true

// Create one HTTPS Container App in the shared environment. Internal app-level
// ingress lets other apps in the environment call it without exposing its
// endpoint to the public internet.
resource mortgageApi 'Microsoft.App/containerApps@2026-07-01' = {
  // Identifies this Azure resource within its deployment scope.
  name: appName
  // Sets the Azure region for this deployment.
  location: location
  // Selects the managed identity for this operation.
  identity: {
    // Uses explicitly assigned managed identities.
    type: 'UserAssigned'
    // Attaches the specified managed identities.
    userAssignedIdentities: {
      // Adds this managed identity to the assigned identity set.
      '${pullIdentityId}': {}
      // Adds this managed identity to the assigned identity set.
      '${mortgagesIdentityId}': {}
    }
  }
  // Configures the settings for this resource or entry.
  properties: {
    // Places the workload in the shared Container Apps environment.
    managedEnvironmentId: environmentId
    // Configures the platform settings for this workload.
    configuration: {
      // Single mode ensures a deployment leaves only one active revision.
      // Limits traffic to a single active revision.
      activeRevisionsMode: 'Single'
      // Pull the image using the dedicated registry identity.
      // Configures authenticated container image pulls.
      registries: [
        {
          // Identifies the container registry used for image pulls.
          server: registryServer
          // Selects the managed identity for this operation.
          identity: pullIdentityId
        }
      ]
      // Keep downstream service keys as Container Apps secrets, not plain env values.
      // Defines platform secrets for use by the workload.
      secrets: [
        {
          // Names the platform secret referenced by the container.
          name: 'product-service-api-key'
          // Supplies the protected value stored in this platform secret.
          value: productServiceApiKey
        }
        {
          // Names the platform secret referenced by the container.
          name: 'eligibility-service-api-key'
          // Supplies the protected value stored in this platform secret.
          value: eligibilityServiceApiKey
        }
      ]
      // Only apps in this environment can reach the API; the external
      // environment load balancer does not make this app's ingress public.
      // Configures HTTP access to the application.
      ingress: {
        // Controls whether ingress is reachable from outside the environment.
        external: false
        // Controls unencrypted ingress traffic.
        allowInsecure: false
        // Routes ingress to the container listening port.
        targetPort: 8080
        // Selects the ingress transport protocol.
        transport: 'auto'
      }
    }
    // Defines the workload containers and replica settings.
    template: {
      // Defines the containers running in the workload.
      containers: [
        {
          // Names the container within the workload.
          name: 'mortgages-api'
          // A supplied digest takes precedence over the mutable quickstart tag.
          // Selects the container image, preferring an immutable reference when supplied.
          image: empty(imageRef) ? '${registryServer}/mortgages-api:${imageTag}' : imageRef
          // Passes configuration and secret references to the container.
          env: [
            // Configure tracing, production proxy headers and the identity.
            { /* Identifies the setting for the telemetry export endpoint. */ name: 'OTEL_EXPORTER_OTLP_ENDPOINT', /* Configures the telemetry export endpoint. */ value: otlpEndpoint }
            { /* Identifies the setting for the telemetry export transport. */ name: 'OTEL_EXPORTER_OTLP_PROTOCOL', /* Configures the telemetry export transport. */ value: otlpProtocol }
            { /* Identifies the setting for the ASP.NET Core hosting environment. */ name: 'ASPNETCORE_ENVIRONMENT', /* Configures the ASP.NET Core hosting environment. */ value: 'Production' }
            { /* Identifies the setting for the forwarded header handling behind the proxy. */ name: 'ASPNETCORE_FORWARDEDHEADERS_ENABLED', /* Configures the forwarded header handling behind the proxy. */ value: 'true' }
            { /* Identifies the setting for the managed identity selected by the Azure credential. */ name: 'AZURE_CLIENT_ID', /* Configures the managed identity selected by the Azure credential. */ value: mortgagesIdentityClientId }
            { /* Identifies the setting for the notification worker hosting mode. */ name: 'Notifications__WorkerModel', /* Configures the notification worker hosting mode. */ value: 'separate' }
            { /* Identifies the messaging namespace setting. */ name: 'Notifications__ServiceBusNamespace', /* Supplies the Service Bus namespace. */ value: serviceBusFqdn }
            { /* Identifies the publisher wake-up queue setting. */ name: 'OutboxPublisher__WakeQueueName', /* Supplies the dedicated wake-up queue. */ value: 'queue-outbox-wakeups' }
            // These IDs identify the trusted tenant, API and calling apps.
            { /* Identifies the setting for the Entra directory tenant ID. */ name: 'AzureAd__TenantId', /* Configures the Entra directory tenant ID. */ value: tenant().tenantId }
            { /* Identifies the setting for the Entra application client ID. */ name: 'AzureAd__ClientId', /* Configures the Entra application client ID. */ value: mortgageApiClientId }
            { /* Identifies the setting for the customer identity accepted by Mortgage API. */ name: 'MortgageApi__CustomerClientId', /* Configures the customer identity accepted by Mortgage API. */ value: customerSessionsIdentityClientId }
            { /* Identifies the setting for the staff application accepted by Mortgage API. */ name: 'MortgageApi__StaffClientId', /* Configures the staff application accepted by Mortgage API. */ value: staffClientId }
            // Call the internal APIs over HTTPS using their separate secrets.
            { /* Identifies the setting for the mock Products API selection. */ name: 'ProductService__UseMock', /* Configures the mock Products API selection. */ value: 'false' }
            { /* Identifies the setting for the Products API base URL. */ name: 'ProductService__BaseUrl', /* Configures the Products API base URL. */ value: 'https://${productsApiFqdn}/' }
            { /* Identifies the setting for the Products API authentication key. */ name: 'ProductService__ApiKey', /* Reads the Products API authentication key from a platform secret. */ secretRef: 'product-service-api-key' }
            { /* Identifies the setting for the Eligibility API base URL. */ name: 'EligibilityService__BaseUrl', /* Configures the Eligibility API base URL. */ value: 'https://${eligibilityApiFqdn}/' }
            { /* Identifies the setting for the Eligibility API authentication key. */ name: 'EligibilityService__ApiKey', /* Reads the Eligibility API authentication key from a platform secret. */ secretRef: 'eligibility-service-api-key' }
            // Use encrypted SQL with managed identity; bootstrap runs migrations.
            { /* Identifies the setting for the persistence provider. */ name: 'Persistence__Provider', /* Configures the persistence provider. */ value: 'SqlServer' }
            { name: 'PrototypeDemo__SeedMortgages', value: 'true' }
            { name: 'PrototypeDemo__CustomerTenantId', value: customerIdentityTenantId }
            { name: 'PrototypeDemo__CustomerObjectId', value: demoCustomerObjectId }
            { /* Identifies the setting for the automatic startup migrations. */ name: 'Persistence__RunMigrationsOnStartup', /* Configures the automatic startup migrations. */ value: 'false' }
            { /* Identifies the setting for the mortgages SQL connection. */ name: 'ConnectionStrings__mortgages', /* Configures the mortgages SQL connection. */ value: 'Server=tcp:${sqlServerFqdn},1433;Database=sqldb-mortgages;Authentication=Active Directory Managed Identity;User Id=${mortgagesIdentityClientId};Encrypt=True;TrustServerCertificate=False;Connection Timeout=30;' }
            // Store uploaded documents in the private Blob container.
            { /* Identifies the setting for the document storage provider. */ name: 'DocumentStorage__Provider', /* Configures the document storage provider. */ value: 'AzureBlob' }
            { /* Identifies the setting for the document storage blob service endpoint. */ name: 'DocumentStorage__BlobServiceUri', /* Configures the document storage blob service endpoint. */ value: 'https://${storageName}.blob.${environment().suffixes.storage}/' }
            { /* Identifies the setting for the private document container. */ name: 'DocumentStorage__ContainerName', /* Configures the private document container. */ value: 'mortgage-documents' }
            { name: 'DocumentAnalysis__Endpoint', value: documentAnalysisEndpoint }
            { name: 'DocumentAnalysis__ClassifierId', value: documentClassifierId }
          ]
          // Allocates compute resources to the container.
          resources: { /* Allocates CPU cores to the container. */ cpu: json('0.5'), /* Allocates memory to the container. */ memory: '1Gi' }
          
          // ================================================================
          // HEALTH CHECK PROBES (Warm Mode Only)
          // ================================================================
          // Health probes monitor app health and determine replica readiness.
          //
          // READINESS PROBE (checks /health/ready):
          //   - Interval: Every 10 seconds
          //   - Failure threshold: 3 consecutive failures
          //   - Purpose: Gates traffic - if unhealthy, Azure doesn't route
          //     requests to this replica
          //   - App must return HTTP 200 OK when ready to serve requests
          //
          // LIVENESS PROBE (checks /health/live):
          //   - Interval: Every 30 seconds
          //   - Failure threshold: 3 consecutive failures
          //   - Purpose: Triggers restart - if unhealthy, Azure restarts
          //     the replica to recover from stuck state
          //   - App must return HTTP 200 OK to indicate alive status
          //
          // WHY DISABLED IN COLD MODE:
          //   - Health checks add startup overhead
          //   - Cold mode apps scale down to 0, so probes are unnecessary
          //   - First request to cold app will trigger new instance startup
          //   - Enabling probes would delay startup without benefit
          //   - Disabled in cold mode to minimize time-to-ready
          //
          // ENDPOINT REQUIREMENTS:
          //   - App must implement /health/ready endpoint
          //   - App must implement /health/live endpoint
          //   - Both endpoints must return { "status": "healthy" } or similar
          //   - On startup, app should return 503 from /health/ready until ready
          //   - After startup, return 200 from both endpoints
          // ================================================================
          probes: deploymentMode == 'warm' ? [
            {
              type: 'Readiness'
              httpGet: {
                path: '/health/ready'
                port: 8080
                scheme: 'HTTP'
              }
              periodSeconds: 10
              failureThreshold: 3
            }
            {
              type: 'Liveness'
              httpGet: {
                path: '/health/live'
                port: 8080
                scheme: 'HTTP'
              }
              periodSeconds: 30
              failureThreshold: 3
            }
          ] : []
        }
      ]
      
      // ================================================================
      // SCALING CONFIGURATION
      // ================================================================
      // Controls how many replicas (instances) this app runs.
      //
      // COLD MODE:
      //   minReplicas: 0
      //     - App scales down to zero when idle
      //     - Saves money: ~$25-30/month per environment
      //     - Trade-off: First request incurs 5-15 second cold start
      //   maxReplicas: 2 (APIs), 1 (web apps)
      //     - Limits maximum concurrent instances
      //     - Prevents runaway scaling due to traffic spike
      //
      // WARM MODE:
      //   minReplicas: 1
      //     - At least one replica ALWAYS RUNNING
      //     - App is ready for immediate requests
      //     - Cost: ~$150-200/month additional per environment
      //     - Benefit: Instant response (<100ms)
      //   maxReplicas: 3 (APIs), 2 (web apps)
      //     - Allows scaling up under load
      //     - More capacity than cold mode for peak traffic
      //
      // HOW SCALING WORKS:
      //   - Azure Container Apps monitors CPU/memory usage
      //   - Automatically scales between min and max replicas
      //   - Scale-out: Adds replicas when demand increases
      //   - Scale-in: Removes replicas when demand decreases
      //   - Scale-out is fast (seconds)
      //   - Scale-in respects graceful shutdown (~30 seconds default)
      //
      // SWITCHING MODES:
      //   - From cold to warm: minReplicas goes from 0 to 1
      //     • Azure immediately spins up 1 replica
      //     • Other replicas may be created if load increases
      //   - From warm to cold: minReplicas goes from 1 to 0
      //     • Existing replicas continue serving requests
      //     • When idle, all replicas scale down to 0
      //     • No data loss, completely reversible
      // ================================================================
      scale: {
        minReplicas: deploymentMode == 'warm' ? 1 : 0
        maxReplicas: deploymentMode == 'warm' ? 3 : 2
      }
    }
  }
  // Passes metadata applied to deployed resources.
  tags: appTags
}

// Return the internal DNS host so the web apps and other APIs can call Mortgage API.
// Returns the app ingress hostname for callers.
output fqdn string = mortgageApi.properties.configuration.ingress.fqdn
