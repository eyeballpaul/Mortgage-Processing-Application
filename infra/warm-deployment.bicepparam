// Warm Deployment Parameters - Keeps minimum 1 replica for all apps
// This prevents cold starts and ensures responsive performance at the cost of always-on billing
// Copy from example.bicepparam and customize, then use:
//   az deployment group create ... --parameters warm-deployment.bicepparam

// Binds these values to the main deployment template.
using './main.bicep'

// Azure Region (uksouth is good for UK-based testing)
param location = 'uksouth'

// Globally unique names (append random suffix to avoid conflicts)
param containerRegistryName = 'mortgagedemoxxx'

// Shared Container Apps environment name for public web and internal API apps.
param containerAppEnvironmentName = 'mortgage-demo-env'

// SQL Server name (must be globally unique)
param sqlServerName = 'mortgage-demo-sql-xxx'

// Storage account name (must be globally unique, lowercase, 3-24 chars)
param documentStorageAccountName = 'mortgagedemostgxxx'

// Container App names
param mortgagesWebAppName = 'mortgages-web'
param staffWebAppName = 'staff-web'
param mortgageApiAppName = 'mortgage-api'
param productsApiAppName = 'products-api'
param eligibilityApiAppName = 'eligibility-api'

// Entra ID Configuration
// Get these from your app registrations in Azure AD
param mortgageApiClientId = '<your-mortgage-api-client-id>'
param staffClientId = '<your-staff-web-client-id>'
param staffClientSecret = '<your-staff-web-secret-value>'

// Container image tag (use 'latest' or specific version)
param imageTag = 'latest'

// Entra object ID of the user or service principal granted AcrPush.
param pipelinePrincipalId = '<your-pipeline-principal-object-id>'

// Set to false when redeploying an existing SQL server.
param createSqlServer = true

// API Keys for internal services
// Generate with: openssl rand -hex 16 (produces 32 char hex string)
param productServiceApiKey = '<your-32-char-random-key>'
param eligibilityServiceApiKey = '<your-32-char-random-key>'

// Deployment Flags
param deployApps = true
param deployBootstrap = false

// Optional Monitoring (leave empty to disable and save cost)
param alertEmail = ''
param otlpEndpoint = ''
param otlpProtocol = 'grpc'

// WARM DEPLOYMENT SETTINGS - Override app scaling to keep minimum 1 replica
// Set these to 'warm' to enable warm deployments with health checks enabled
// Deployment mode: 'cold' (scale to 0) or 'warm' (minimum 1 replica always on)
param deploymentMode = 'warm'

// Health check settings for warm deployments
// Enable readiness health checks when deployment mode is 'warm'
param enableHealthChecks = true
// Enable liveness health checks when deployment mode is 'warm'
param enableLivenessChecks = true
