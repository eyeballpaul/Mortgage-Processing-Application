// Deploy the stateless, internal Eligibility API. It has no database; Mortgage
// API supplies fictional inputs and stores the resulting decision itself.
// Deploys this template at resource-group scope.
targetScope = 'resourceGroup'

// Container App name and deployment region.
// Name assigned to the Container App.
param name string
// Azure region in which resources are deployed.
param location string
// Existing environment, registry host and pull identity for the image.
// Resource ID of the shared Container Apps environment.
param environmentId string
// Managed identity resource ID used to pull private images.
param pullIdentityId string
// Registry hostname used to pull workload images.
param registryServer string
// Use imageTag for ordinary deployments or imageRef for an immutable digest.
// Image tag used when an immutable image reference is not supplied.
param imageTag string
// Optional immutable image reference overriding the tagged image.
param imageRef string = ''
// Common resource tags and optional OTLP tracing configuration.
// Metadata applied to deployed resources.
param tags object
// Optional endpoint receiving OpenTelemetry exports.
param otlpEndpoint string
// Transport protocol used for OpenTelemetry exports.
param otlpProtocol string

// Shared secure key: the Mortgage API must be configured with the matching value.
@secure()
// Shared secret used to authenticate calls to Eligibility API.
param eligibilityServiceApiKey string

// ============================================================================
// DEPLOYMENT MODE PARAMETERS (Cold vs. Warm)
// ============================================================================
// See main.bicep for detailed explanation of cold/warm deployment modes.
// These parameters are passed down from main.bicep to control scaling and
// health checks for this individual app (Eligibility API).
//
// COLD MODE (deploymentMode='cold'):
//   - minReplicas: 0 (scales down when idle)
//   - maxReplicas: 3 (APIs)
//   - Health checks: Disabled
//   - Cost: Minimal
//   - Use for: Development, cost-conscious deployments
//
// WARM MODE (deploymentMode='warm'):
//   - minReplicas: 1 (always at least 1 running)
//   - maxReplicas: 3 (APIs)
//   - Health checks: Enabled (readiness & liveness probes)
//   - Cost: Higher but predictable
//   - Use for: Demos, staging, testing, production
// ============================================================================
param deploymentMode string = 'cold'
param enableHealthChecks bool = true
param enableLivenessChecks bool = true

// Run an HTTPS app in the shared environment with internal-only app ingress.
resource eligibilityApi 'Microsoft.App/containerApps@2026-07-01' = {
  // Identifies this Azure resource within its deployment scope.
  name: name
  // Sets the Azure region for this deployment.
  location: location
  // Selects the managed identity for this operation.
  identity: {
    // Uses explicitly assigned managed identities.
    type: 'UserAssigned'
    // Attaches the specified managed identities.
    userAssignedIdentities: { /* Adds this managed identity to the assigned identity set. */ '${pullIdentityId}': {} }
  }
  // Configures the settings for this resource or entry.
  properties: {
    // Use the common environment and a single active revision per release.
    // Places the workload in the shared Container Apps environment.
    managedEnvironmentId: environmentId
    // Configures the platform settings for this workload.
    configuration: {
      // Limits traffic to a single active revision.
      activeRevisionsMode: 'Single'
      // The registry pull identity is not used for application authorization.
      // Configures authenticated container image pulls.
      registries: [{ /* Identifies the container registry used for image pulls. */ server: registryServer, /* Selects the managed identity for this operation. */ identity: pullIdentityId }]
      // Store the shared API key as a platform secret.
      // Defines platform secrets for use by the workload.
      secrets: [{ /* Names the platform secret referenced by the container. */ name: 'eligibility-service-api-key', /* Supplies the protected value stored in this platform secret. */ value: eligibilityServiceApiKey }]
      // Other apps in this environment can call the API; internet clients cannot.
      // Configures HTTP access to the application.
      ingress: { /* Controls whether ingress is reachable from outside the environment. */ external: false, /* Controls unencrypted ingress traffic. */ allowInsecure: false, /* Routes ingress to the container listening port. */ targetPort: 8080, /* Selects the ingress transport protocol. */ transport: 'auto' }
    }
    // Defines the workload containers and replica settings.
    template: {
      // Defines the containers running in the workload.
      containers: [{
        // Names the container within the workload.
        name: 'eligibility-api'
        // Prefer immutable digest references when the release workflow supplies one.
        // Selects the container image, preferring an immutable reference when supplied.
        image: empty(imageRef) ? '${registryServer}/eligibility-api:${imageTag}' : imageRef
        // Passes configuration and secret references to the container.
        env: [
          // Production hosting, optional telemetry, and authentication for API callers.
          { /* Identifies the setting for the ASP.NET Core hosting environment. */ name: 'ASPNETCORE_ENVIRONMENT', /* Configures the ASP.NET Core hosting environment. */ value: 'Production' }
          { /* Identifies the setting for the telemetry export endpoint. */ name: 'OTEL_EXPORTER_OTLP_ENDPOINT', /* Configures the telemetry export endpoint. */ value: otlpEndpoint }
          { /* Identifies the setting for the telemetry export transport. */ name: 'OTEL_EXPORTER_OTLP_PROTOCOL', /* Configures the telemetry export transport. */ value: otlpProtocol }
          { /* Identifies the setting for the Eligibility API authentication key. */ name: 'EligibilityService__ApiKey', /* Reads the Eligibility API authentication key from a platform secret. */ secretRef: 'eligibility-service-api-key' }
        ]
        // Use the smallest configured CPU/memory allocation for this stateless API.
        // Allocates compute resources to the container.
        resources: { /* Allocates CPU cores to the container. */ cpu: json('0.25'), /* Allocates memory to the container. */ memory: '0.5Gi' }
        // Health checks disabled in cold mode to reduce startup load; enabled in warm mode.
        probes: deploymentMode == 'warm' ? [
          { /* Selects the readiness probe used for routing. */ type: 'Readiness', /* Defines the HTTP health check request. */ httpGet: { /* Selects the HTTP health endpoint. */ path: '/health/ready', /* Selects the container port for the health check. */ port: 8080, /* Selects the protocol used for the HTTP probe. */ scheme: 'HTTP' }, /* Sets the interval between health checks. */ periodSeconds: 10, /* Sets consecutive probe failures before action. */ failureThreshold: 3 }
          { /* Selects the liveness probe used for restarts. */ type: 'Liveness', /* Defines the HTTP health check request. */ httpGet: { /* Selects the HTTP health endpoint. */ path: '/health/live', /* Selects the container port for the health check. */ port: 8080, /* Selects the protocol used for the HTTP probe. */ scheme: 'HTTP' }, /* Sets the interval between health checks. */ periodSeconds: 30, /* Sets consecutive probe failures before action. */ failureThreshold: 3 }
        ] : []
      }]
      // Cold mode: scale to 0 when idle. Warm mode: maintain minimum 1 replica for immediate response.
      scale: { /* Sets the minimum number of workload replicas. */ minReplicas: deploymentMode == 'warm' ? 1 : 0, /* Caps the number of workload replicas. */ maxReplicas: deploymentMode == 'warm' ? 3 : 2 }
    }
  }
  // Passes metadata applied to deployed resources.
  tags: tags
}

// Return this internal host for Mortgage API's configured service URL.
// Returns the app ingress hostname for callers.
output fqdn string = eligibilityApi.properties.configuration.ingress.fqdn
