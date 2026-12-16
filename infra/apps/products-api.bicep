// Deploy the private Products API and its SQL-backed catalog connection.
// Shared SQL, registry and managed identities are created by main.bicep.
// Deploys this template at resource-group scope.
targetScope = 'resourceGroup'

// Registry host and pull identity used to fetch the app image without credentials.
// Registry hostname used to pull workload images.
param registryServer string
// Managed identity resource ID used to pull private images.
param pullIdentityId string
// Shared Container Apps environment and runtime identity settings.
// Resource ID of the shared Container Apps environment.
param environmentId string
// Client ID of the managed identity used by the Products API.
param productsIdentityClientId string
// Private SQL host and identity resource ID for the Products database.
// SQL server hostname used by database clients.
param sqlServerFqdn string
// Resource ID of the managed identity used by the Products API.
param productsIdentityId string
// Container App name, shared service key, and optional tracing configuration.
// Name assigned to this Container App.
param appName string
@secure()
// Shared secret used to authenticate calls to Products API.
param productServiceApiKey string
// Optional endpoint receiving OpenTelemetry exports.
param otlpEndpoint string
// Transport protocol used for OpenTelemetry exports.
param otlpProtocol string
// Use imageTag for ordinary deployments or imageRef for an immutable digest.
// Image tag used when an immutable image reference is not supplied.
param imageTag string
// Optional immutable image reference overriding the tagged image.
param imageRef string = ''
// Resource tags and Azure deployment region.
// Shared metadata applied to deployed resources.
param appTags object
// Azure region in which resources are deployed.
param location string

// ============================================================================
// DEPLOYMENT MODE PARAMETERS (Cold vs. Warm)
// ============================================================================
// See main.bicep for detailed explanation of cold/warm deployment modes.
// These parameters are passed down from main.bicep to control scaling and
// health checks for this individual app (Products API).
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

// Create one HTTPS Container App in the shared environment. Internal app-level
// ingress allows calls from other apps in this environment only.
resource productsApi 'Microsoft.App/containerApps@2026-07-01' = {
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
	  '${productsIdentityId}': {}
	}
  }
  // Configures the settings for this resource or entry.
  properties: {
	// Place the app in the shared environment and retain only one active revision.
	// Places the workload in the shared Container Apps environment.
	managedEnvironmentId: environmentId
	// Configures the platform settings for this workload.
	configuration: {
	  // Limits traffic to a single active revision.
	  activeRevisionsMode: 'Single'
	  // Pull the image using a separate identity from the runtime SQL identity.
	  // Configures authenticated container image pulls.
	  registries: [
		{
		  // Identifies the container registry used for image pulls.
		  server: registryServer
		  // Selects the managed identity for this operation.
		  identity: pullIdentityId
		}
	  ]
	  // Keep the shared service key out of ordinary environment-variable values.
	  // Defines platform secrets for use by the workload.
	  secrets: [
		{
		  // Names the platform secret referenced by the container.
		  name: 'product-service-api-key'
		  // Supplies the protected value stored in this platform secret.
		  value: productServiceApiKey
		}
	  ]
	  // Internal ingress keeps this API unavailable from the public internet.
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
		  name: 'products-api'
		  // Prefer a digest-pinned image when one is provided by release tooling.
		  // Selects the container image, preferring an immutable reference when supplied.
		  image: empty(imageRef) ? '${registryServer}/products-api:${imageTag}' : imageRef
		  // Passes configuration and secret references to the container.
		  env: [
            // Optional tracing and forwarded headers configure web telemetry.
            // The remaining settings select the identity, shared key and
            // encrypted Products SQL connection; bootstrap handles migrations.
            { /* Identifies the setting for the telemetry export endpoint. */ name: 'OTEL_EXPORTER_OTLP_ENDPOINT', /* Configures the telemetry export endpoint. */ value: otlpEndpoint }
            { /* Identifies the setting for the telemetry export transport. */ name: 'OTEL_EXPORTER_OTLP_PROTOCOL', /* Configures the telemetry export transport. */ value: otlpProtocol }
			{
			  // Identifies the setting for the forwarded header handling behind the proxy.
			  name: 'ASPNETCORE_FORWARDEDHEADERS_ENABLED'
			  // Configures the forwarded header handling behind the proxy.
			  value: 'true'
			}
			{
			  // Identifies the setting for the managed identity selected by the Azure credential.
			  name: 'AZURE_CLIENT_ID'
			  // Configures the managed identity selected by the Azure credential.
			  value: productsIdentityClientId
			}
			{
			  // Identifies the setting for the Products API authentication key.
			  name: 'ProductService__ApiKey'
			  // Reads the Products API authentication key from a platform secret.
			  secretRef: 'product-service-api-key'
			}
			{
			  // Identifies the setting for the persistence provider.
			  name: 'Persistence__Provider'
			  // Configures the persistence provider.
			  value: 'SqlServer'
			}
			{
			  // Identifies the setting for the automatic startup migrations.
			  name: 'Persistence__RunMigrationsOnStartup'
			  // Configures the automatic startup migrations.
			  value: 'false'
			}
			{
			  // Identifies the setting for the products SQL connection.
			  name: 'ConnectionStrings__products'
			  // Configures the products SQL connection.
			  value: 'Server=tcp:${sqlServerFqdn},1433;Database=sqldb-products;Authentication=Active Directory Managed Identity;User Id=${productsIdentityClientId};Encrypt=True;TrustServerCertificate=False;Connection Timeout=30;'
			}
		  ]
		  // Allocates compute resources to the container.
		  resources: {
			// A modest fixed allocation keeps the interview prototype small.
			// Allocates CPU cores to the container.
			cpu: json('0.5')
			// Allocates memory to the container.
			memory: '1Gi'
		  }
		  // Health checks disabled in cold mode to reduce startup load; enabled in warm mode.
		  probes: deploymentMode == 'warm' ? [
			// Readiness controls traffic routing; liveness detects a stuck app.
			{
			  // Selects the readiness probe used for routing.
			  type: 'Readiness'
			  // Defines the HTTP health check request.
			  httpGet: {
				// Selects the HTTP health endpoint.
				path: '/health/ready'
				// Selects the container port for the health check.
				port: 8080
				// Selects the protocol used for the HTTP probe.
				scheme: 'HTTP'
			  }
			  // Sets the interval between health checks.
			  periodSeconds: 10
			  // Sets consecutive probe failures before action.
			  failureThreshold: 3
			}
			{
			  // Selects the liveness probe used for restarts.
			  type: 'Liveness'
			  // Defines the HTTP health check request.
			  httpGet: {
				// Selects the HTTP health endpoint.
				path: '/health/live'
				// Selects the container port for the health check.
				port: 8080
				// Selects the protocol used for the HTTP probe.
				scheme: 'HTTP'
			  }
			  // Sets the interval between health checks.
			  periodSeconds: 30
			  // Sets consecutive probe failures before action.
			  failureThreshold: 3
			}
		  ] : []
		}
	  ]
	  // Cold mode: scale to 0 when idle. Warm mode: maintain minimum 1 replica for immediate response.
	  scale: {
		// Sets the minimum number of workload replicas.
		minReplicas: deploymentMode == 'warm' ? 1 : 0
		// Caps the number of workload replicas.
		maxReplicas: deploymentMode == 'warm' ? 3 : 2
	  }
	}
  }
  // Passes metadata applied to deployed resources.
  tags: appTags
}

// Return the internal DNS host for calls from Mortgage API.
// Returns the app ingress hostname for callers.
output fqdn string = productsApi.properties.configuration.ingress.fqdn
