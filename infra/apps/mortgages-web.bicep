// Deploy the public customer journey. The web app owns only customer sessions
// and Data Protection keys; mortgage application data stays behind Mortgage API.
// Deploys this template at resource-group scope.
targetScope = 'resourceGroup'

// Registry host and pull identity used to fetch this app's image.
// Registry hostname used to pull workload images.
param registryServer string
// Managed identity resource ID used to pull private images.
param pullIdentityId string
// Shared Container Apps environment and customer identity client ID.
// Resource ID of the shared Container Apps environment.
param environmentId string
// Client ID of the managed identity used by the customer sessions.
param customerSessionsIdentityClientId string
// Private SQL host for sessions, internal Mortgage API host, and attached identity resource ID.
// SQL server hostname used by database clients.
param sqlServerFqdn string
// Internal Mortgage API hostname used by callers.
param mortgageApiFqdn string
// Resource ID of the managed identity used by the customer sessions.
param customerSessionsIdentityId string
// Storage account name for this app's separate Data Protection key container.
// Storage account name used to construct blob endpoints.
param storageName string
// App name and Mortgage API client ID used to request the API token.
// Name assigned to this Container App.
param appName string
// Entra application client ID identifying Mortgage API.
param mortgageApiClientId string
@secure()
param operatorHealthKey string = ''
param customerIdentityTenantId string = ''
param customerIdentityClientId string = ''
param customerIdentityInstance string = ''
@secure()
param customerIdentityClientSecret string = ''
// Optional distributed tracing settings.
// Optional endpoint receiving OpenTelemetry exports.
param otlpEndpoint string
// Transport protocol used for OpenTelemetry exports.
param otlpProtocol string
// Use imageTag for ordinary deployments or imageRef for an immutable digest.
// Image tag used when an immutable image reference is not supplied.
param imageTag string
// Optional immutable image reference overriding the tagged image.
param imageRef string = ''
param customDomains array = []
// Common resource tags and Azure deployment region.
// Shared metadata applied to deployed resources.
param appTags object
// Azure region in which resources are deployed.
param location string

// ============================================================================
// DEPLOYMENT MODE PARAMETERS (Cold vs. Warm)
// ============================================================================
// See main.bicep for detailed explanation of cold/warm deployment modes.
// These parameters are passed down from main.bicep to control scaling and
// health checks for this individual app (Mortgages Web - Customer Portal).
//
// COLD MODE (deploymentMode='cold'):
//   - minReplicas: 0 (scales down when idle)
//   - maxReplicas: 1 (web apps, lower than APIs)
//   - Health checks: Disabled
//   - Cost: Minimal
//   - Use for: Development, cost-conscious deployments
//
// WARM MODE (deploymentMode='warm'):
//   - minReplicas: 1 (always at least 1 running)
//   - maxReplicas: 2 (web apps, lower than APIs)
//   - Health checks: Enabled (readiness & liveness probes)
//   - Cost: Higher but predictable
//   - Use for: Demos, staging, testing, production
// ============================================================================
param deploymentMode string = 'cold'
param enableHealthChecks bool = true
param enableLivenessChecks bool = true
var customerIdentityEnabled = !empty(customerIdentityTenantId) && !empty(customerIdentityClientId) && !empty(customerIdentityInstance) && !empty(customerIdentityClientSecret)

// Expose the customer web app publicly over HTTPS while retaining a private
// connection to SQL, Blob and the internal Mortgage API.
resource mortgagesWeb 'Microsoft.App/containerApps@2026-07-01' = {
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
	  '${customerSessionsIdentityId}': {}
	}
  }
  // Configures the settings for this resource or entry.
  properties: {
	// Places the workload in the shared Container Apps environment.
	managedEnvironmentId: environmentId
	// Configures the platform settings for this workload.
	configuration: {
	  // Single mode makes the selected deployment revision the only active one.
	  // Limits traffic to a single active revision.
	  activeRevisionsMode: 'Single'
	  // Pull the image with the dedicated identity; runtime uses the customer identity.
	  // Configures authenticated container image pulls.
	  registries: [
		{
		  // Identifies the container registry used for image pulls.
		  server: registryServer
		  // Selects the managed identity for this operation.
		  identity: pullIdentityId
		}
	  ]
      secrets: concat(empty(operatorHealthKey) ? [] : [
        {
          name: 'operator-health-key'
          value: operatorHealthKey
        }
      ], customerIdentityEnabled ? [
        {
          name: 'customer-identity-client-secret'
          value: customerIdentityClientSecret
        }
      ] : [])
	  // Configures HTTP access to the application.
	  ingress: {
        customDomains: customDomains
		// Public HTTPS is intentional for the customer browser journey.
		// Controls whether ingress is reachable from outside the environment.
		external: true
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
		  name: 'mortgages-web'
		  // Use the immutable digest supplied by release tooling when available.
		  // Selects the container image, preferring an immutable reference when supplied.
		  image: empty(imageRef) ? '${registryServer}/mortgages-web:${imageTag}' : imageRef
		  // Passes configuration and secret references to the container.
		  env: concat([
            // Configure telemetry and production proxy handling, then select
            // the customer identity and request its application API scope.
            // The remaining settings use private SQL sessions and Blob keys.
            { /* Identifies the setting for the telemetry export endpoint. */ name: 'OTEL_EXPORTER_OTLP_ENDPOINT', /* Configures the telemetry export endpoint. */ value: otlpEndpoint }
            { /* Identifies the setting for the telemetry export transport. */ name: 'OTEL_EXPORTER_OTLP_PROTOCOL', /* Configures the telemetry export transport. */ value: otlpProtocol }
			{
			  // Identifies the setting for the ASP.NET Core hosting environment.
			  name: 'ASPNETCORE_ENVIRONMENT'
			  // Configures the ASP.NET Core hosting environment.
			  value: 'Production'
			}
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
			  value: customerSessionsIdentityClientId
			}
			{
			  // Identifies the setting for the Mortgage API base URL.
			  name: 'MortgageApi__BaseUrl'
			  // Configures the Mortgage API base URL.
			  value: 'https://${mortgageApiFqdn}/'
			}
			{
			  // Identifies the setting for the OAuth scope requested for Mortgage API.
			  name: 'MortgageApi__Scope'
			  // Configures the OAuth scope requested for Mortgage API.
			  value: 'api://${mortgageApiClientId}/.default'
			}
			{
			  // Identifies the setting for the session persistence provider.
			  name: 'Session__Provider'
			  // Configures the session persistence provider.
			  value: 'SqlServer'
			}
			{
			  // Identifies the setting for the customer sessions SQL connection.
			  name: 'ConnectionStrings__customersessions'
			  // Configures the customer sessions SQL connection.
			  value: 'Server=tcp:${sqlServerFqdn},1433;Database=sqldb-customer-sessions;Authentication=Active Directory Managed Identity;User Id=${customerSessionsIdentityClientId};Encrypt=True;TrustServerCertificate=False;Connection Timeout=30;'
			}
			{
			  // Identifies the setting for the shared data-protection key blob location.
			  name: 'DataProtection__BlobUri'
			  // Configures the shared data-protection key blob location.
			  value: 'https://${storageName}.blob.${environment().suffixes.storage}/data-protection/keys.xml'
			}
		  ], empty(operatorHealthKey) ? [] : [
            {
              name: 'HealthChecks__OperatorKey'
              secretRef: 'operator-health-key'
            }
          ], customerIdentityEnabled ? [
            { name: 'CustomerIdentity__Enabled', value: 'true' }
            { name: 'CustomerIdentity__Instance', value: customerIdentityInstance }
            { name: 'CustomerIdentity__TenantId', value: customerIdentityTenantId }
            { name: 'CustomerIdentity__ClientId', value: customerIdentityClientId }
            { name: 'CustomerIdentity__ClientSecret', secretRef: 'customer-identity-client-secret' }
          ] : [])
		  // Allocates compute resources to the container.
		  resources: {
			// Allocates CPU cores to the container.
			cpu: json('0.5')
			// Allocates memory to the container.
			memory: '1Gi'
		  }
		  // Health checks disabled in cold mode to reduce startup load; enabled in warm mode.
		  probes: deploymentMode == 'warm' ? [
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
		maxReplicas: deploymentMode == 'warm' ? 2 : 1
	  }
	}
  }
  // Passes metadata applied to deployed resources.
  tags: appTags
}

// Return the public ingress hostname for display and readiness checks.
// Returns the app ingress hostname for callers.
output fqdn string = mortgagesWeb.properties.configuration.ingress.fqdn
