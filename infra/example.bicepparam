// Example Bicep parameters file for cost-optimized deployment
// Copy this to main.bicepparam and customize for your environment

// Binds these example values to the main deployment template.
using './main.bicep'

// Azure Region (uksouth is good for UK-based testing)
// Azure region in which resources are deployed.
param location = 'uksouth'

// Globally unique names (append random suffix to avoid conflicts)
// Example: mortgagedemo2024
// Globally unique registry name for workload images.
param containerRegistryName = 'mortgagedemoxxx'

// Shared Container Apps environment name for public web and internal API apps.
// Name of the shared Container Apps environment.
param containerAppEnvironmentName = 'mortgage-demo-env'

// SQL Server name (must be globally unique)
// Globally unique name of the SQL logical server.
param sqlServerName = 'mortgage-demo-sql-xxx'

// Storage account name (must be globally unique, lowercase, 3-24 chars)
// Globally unique storage account name for private blobs.
param documentStorageAccountName = 'mortgagedemostgxxx'

// Container App names
// Container App name for the customer web app.
param mortgagesWebAppName = 'mortgages-web'
// Container App name for the staff web app.
param staffWebAppName = 'staff-web'
// Container App name for the Mortgage API.
param mortgageApiAppName = 'mortgage-api'
// Container App name for the Products API.
param productsApiAppName = 'products-api'
// Container App name for the Eligibility API.
param eligibilityApiAppName = 'eligibility-api'

// Entra ID Configuration
// Get these from your app registrations in Azure AD
// Entra application client ID identifying Mortgage API.
param mortgageApiClientId = '<your-mortgage-api-client-id>'
// Entra application client ID identifying the staff web app.
param staffClientId = '<your-staff-web-client-id>'
// Entra client secret used by the staff web app.
param staffClientSecret = '<your-staff-web-secret-value>'

// Container image tag (use 'latest' or specific version)
// Image tag used when an immutable image reference is not supplied.
param imageTag = 'latest'

// Entra object ID of the user or service principal granted AcrPush.
// The subscription ID returned by az account show --query id is not this value.
// Directory object ID granted permission to push images.
param pipelinePrincipalId = '<your-pipeline-principal-object-id>'

// Set to false when redeploying an existing SQL server.
// Controls whether creation-only SQL administrator settings are supplied.
param createSqlServer = true

// API Keys for internal services
// Generate with: openssl rand -hex 16 (produces 32 char hex string)
// Shared secret used to authenticate calls to Products API.
param productServiceApiKey = '<your-32-char-random-key>'
// Shared secret used to authenticate calls to Eligibility API.
param eligibilityServiceApiKey = '<your-32-char-random-key>'

// Deployment Flags
// Controls deployment of the Container Apps workloads.
param deployApps = true          // Deploy Container Apps after images are pushed
// Controls deployment of the database bootstrap job.
param deployBootstrap = false    // Deploy database bootstrap job

// Optional Monitoring (leave empty to disable and save cost)
// Optional recipient for the server-error alert.
param alertEmail = ''            // Set to email to enable 5xx alerts (adds cost)
// Optional endpoint receiving OpenTelemetry exports.
param otlpEndpoint = ''          // Set to OTLP endpoint to enable trace export
// Transport protocol used for OpenTelemetry exports.
param otlpProtocol = 'grpc'      // 'grpc' or 'http/protobuf'

// Deployment Mode Settings
// Choose 'cold' for cost optimization (scales to 0, $25-30/month) or
// 'warm' for performance (keeps min 1 replica, $180-225/month).
// See docs/deployment-modes-quick-start.md for detailed comparison.
// Deployment mode: 'cold' (scale to 0) or 'warm' (minimum 1 replica always on)
param deploymentMode = 'cold'    // Use 'warm' to keep apps always responsive

// Health check settings for warm deployments (ignored in cold mode)
// Enable readiness health checks when deployment mode is 'warm'
param enableHealthChecks = true
// Enable liveness health checks when deployment mode is 'warm'
param enableLivenessChecks = true
