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

// Names the shared Container Apps environment and VNet.
@description('Shared Container Apps managed environment name.')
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

@description('Deploy the optional monitoring alerts when an email address is supplied.')
// Controls deployment of optional monitoring alerts.
param deployAlerts bool = true

// A nonempty address enables a paid alert after apps are deployed. Clearing it
// in an incremental deployment does not delete an alert that already exists.
@description('Optional email for the paid Azure Monitor 5xx log alert; leave empty to disable it.')
// Optional recipient for the server-error alert.
param alertEmail string = ''

// Look up the built-in AcrPush role ID in this subscription so the deployment
// principal can upload images.
var acrPushRoleDefinitionId = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '8311e382-0749-4cb8-b61a-304f252e45ec')
// Look up the built-in AcrPull role ID so Container Apps can download images.
var acrPullRoleDefinitionId = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '7f951dda-4ed3-4680-a7ca-43fe172d538d')
// Common labels identify resources managed by this prototype, including during
// the cautious deletion workflow; they are not an authorization boundary.
var appTags = {
  // Labels the application owning this resource.
  application: 'pd-mortgages-demo'
  // Records the tool responsible for this deployment.
  managedBy: 'bicep'
}

// Training storage contains generated fictional examples only, never customer documents.
var cognitiveUserRoleId = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', 'a97b65f3-24c7-4388-baec-2e87135dc908')

module documentIntelligence './document-analysis/account.bicep' = {
  name: 'document-intelligence-account'
  params: {
    name: documentAnalysisName
    location: location
    tags: appTags
  }
}

resource documentIntelligenceAccount 'Microsoft.CognitiveServices/accounts@2025-06-01' existing = {
  name: documentAnalysisName
}

resource trainingStorage 'Microsoft.Storage/storageAccounts@2026-09-01' = {
  name: documentTrainingStorageName
  location: location
  kind: 'StorageV2'
  sku: {
    name: 'Standard_LRS'
  }
  properties: {
    allowBlobPublicAccess: false
    allowSharedKeyAccess: false
    minimumTlsVersion: 'TLS1_2'
    publicNetworkAccess: 'Enabled'
    supportsHttpsTrafficOnly: true
  }
  tags: appTags
}

resource trainingContainer 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01' = {
  name: '${trainingStorage.name}/default/classifier-training'
  properties: {
    publicAccess: 'None'
  }
}

resource trainingWriter 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(trainingStorage.id, pipelinePrincipalId, 'training-writer')
  scope: trainingStorage
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', 'ba92f5b4-2d11-453d-a403-e96b0029c9fe')
    principalId: pipelinePrincipalId
    principalType: pipelinePrincipalType
  }
}

resource trainingReader 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(trainingContainer.id, documentIntelligenceAccount.id, 'training-reader')
  scope: trainingContainer
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '2a2b9908-6ea1-4ae2-8e65-a410df84e7d1')
    principalId: documentIntelligence.outputs.principalId
    principalType: 'ServicePrincipal'
  }
}

resource documentAnalysisPipelineRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(documentIntelligenceAccount.id, pipelinePrincipalId, 'cognitive-user')
  scope: documentIntelligenceAccount
  properties: {
    roleDefinitionId: cognitiveUserRoleId
    principalId: pipelinePrincipalId
    principalType: pipelinePrincipalType
  }
  dependsOn: [documentIntelligence]
}

resource documentAnalysisMortgageRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(documentIntelligenceAccount.id, mortgagesIdentity.id, 'cognitive-user')
  scope: documentIntelligenceAccount
  properties: {
    roleDefinitionId: cognitiveUserRoleId
    principalId: mortgagesIdentity.properties.principalId
    principalType: 'ServicePrincipal'
  }
  dependsOn: [documentIntelligence]
}

// Create the prototype VNet. Its /16 range contains one delegated Container
// Apps subnet and a separate subnet for SQL and Blob private endpoints.
resource virtualNetwork 'Microsoft.Network/virtualNetworks@2024-05-01' = {
  // Identifies this Azure resource within its deployment scope.
  name: 'vnet-pd-mortgage-prototype'
  // Sets the Azure region for this deployment.
  location: location
  // Configures the settings for this resource or entry.
  properties: {
    // Defines the virtual network address space.
    addressSpace: {
      // Defines the network address ranges.
      addressPrefixes: ['10.42.0.0/16']
    }
  }
  // Passes metadata applied to deployed resources.
  tags: appTags
}

// Delegate this subnet to the shared Container Apps environment. Public web
// apps use external ingress; APIs use internal app-level ingress in this
// environment.
resource appSubnet 'Microsoft.Network/virtualNetworks/subnets@2024-05-01' = {
  // Places this child resource under its parent.
  parent: virtualNetwork
  // Identifies this Azure resource within its deployment scope.
  name: 'snet-pd-mortgage-apps'
  // Configures the settings for this resource or entry.
  properties: {
    // Reserves this subnet address range.
    addressPrefix: '10.42.0.0/24'
    // Delegates subnet management to the specified service.
    delegations: [
      {
        // Names the subnet delegation.
        name: 'container-apps'
        // Configures the settings for this resource or entry.
        properties: {
          // Selects the Azure service delegated to the subnet.
          serviceName: 'Microsoft.App/environments'
        }
      }
    ]
  }
}

// Reserve a separate subnet for SQL and Blob private endpoints. Serialize VNet
// subnet updates because Azure can reject concurrent operations on one VNet.
resource privateEndpointSubnet 'Microsoft.Network/virtualNetworks/subnets@2024-05-01' = {
  // Places this child resource under its parent.
  parent: virtualNetwork
  // Identifies this Azure resource within its deployment scope.
  name: 'snet-pd-mortgage-private'
  // Configures the settings for this resource or entry.
  properties: {
    // Reserves this subnet address range.
    addressPrefix: '10.42.1.0/24'
    // Controls subnet policies for private endpoints.
    privateEndpointNetworkPolicies: 'Disabled'
  }
  // Orders this deployment after the listed resources.
  dependsOn: [
    appSubnet
  ]
}

// The private SQL DNS zone holds records pointing the normal SQL hostname at
// its private endpoint. Azure Private DNS zones use the global location.
resource sqlPrivateDns 'Microsoft.Network/privateDnsZones@2024-06-01' = {
  // Identifies this Azure resource within its deployment scope.
  name: 'privatelink.database.windows.net'
  // Sets the Azure region for this deployment.
  location: 'global'
  // Passes metadata applied to deployed resources.
  tags: appTags
}

// The equivalent private DNS zone resolves Blob storage to its private endpoint.
resource blobPrivateDns 'Microsoft.Network/privateDnsZones@2024-06-01' = {
  // Identifies this Azure resource within its deployment scope.
  name: 'privatelink.blob.core.windows.net'
  // Sets the Azure region for this deployment.
  location: 'global'
  // Passes metadata applied to deployed resources.
  tags: appTags
}

// Link the SQL zone to this VNet so workloads can resolve the private address;
// automatic registration of unrelated VMs is disabled.
resource sqlPrivateDnsLink 'Microsoft.Network/privateDnsZones/virtualNetworkLinks@2024-06-01' = {
  // Places this child resource under its parent.
  parent: sqlPrivateDns
  // Identifies this Azure resource within its deployment scope.
  name: 'link-pd-mortgage-vnet'
  // Sets the Azure region for this deployment.
  location: 'global'
  // Configures the settings for this resource or entry.
  properties: {
    // Identifies the network linked to the DNS zone.
    virtualNetwork: { /* References the Azure resource used by this configuration. */ id: virtualNetwork.id }
    // Controls automatic DNS registration for the linked network.
    registrationEnabled: false
  }
}

// Link the Blob zone to the same VNet for private storage name resolution.
resource blobPrivateDnsLink 'Microsoft.Network/privateDnsZones/virtualNetworkLinks@2024-06-01' = {
  // Places this child resource under its parent.
  parent: blobPrivateDns
  // Identifies this Azure resource within its deployment scope.
  name: 'link-pd-mortgage-vnet'
  // Sets the Azure region for this deployment.
  location: 'global'
  // Configures the settings for this resource or entry.
  properties: {
    // Identifies the network linked to the DNS zone.
    virtualNetwork: { /* References the Azure resource used by this configuration. */ id: virtualNetwork.id }
    // Controls automatic DNS registration for the linked network.
    registrationEnabled: false
  }
}

// Store container images in a Basic registry. Its endpoint is public, but admin
// credentials are disabled; pushes and pulls use the scoped identities below.
resource registry 'Microsoft.ContainerRegistry/registries@2025-11-01' = {
  // Identifies this Azure resource within its deployment scope.
  name: containerRegistryName
  // Sets the Azure region for this deployment.
  location: location
  // Selects the resource service tier and capacity.
  sku: {
	// Selects the resource SKU.
	name: 'Basic'
  }
  // Configures the settings for this resource or entry.
  properties: {
	// Controls use of registry administrator credentials.
	adminUserEnabled: false
	// Controls access through the public service endpoint.
	publicNetworkAccess: 'Enabled'
  }
  // Passes metadata applied to deployed resources.
  tags: appTags
}

// Grant the selected deployment principal push access at this registry's scope.
// A deterministic GUID keeps redeployments from creating duplicate assignments;
// other existing assignments can also grant access.
resource pipelinePushRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  // Identifies this Azure resource within its deployment scope.
  name: guid(registry.id, pipelinePrincipalId, acrPushRoleDefinitionId)
  // Limits the role assignment to this resource.
  scope: registry
  // Configures the settings for this resource or entry.
  properties: {
	// Selects the Azure role granted by this assignment.
	roleDefinitionId: acrPushRoleDefinitionId
	// Identifies the directory principal receiving the role.
	principalId: pipelinePrincipalId
	// Specifies the type of directory principal.
	principalType: pipelinePrincipalType
  }
}

// This retained identity lets the environment pull private registry images
// without a registry password; the role assignment is defined below.
resource imagePullIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2024-11-30' = {
  // Identifies this Azure resource within its deployment scope.
  name: 'mortgage-demo-env-pull'
  // Sets the Azure region for this deployment.
  location: location
  // Passes metadata applied to deployed resources.
  tags: appTags
}

// The Mortgage API uses this identity for SQL and documents.
resource mortgagesIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2024-11-30' = {
  // Identifies this Azure resource within its deployment scope.
  name: 'mortgage-demo-env-mortgages'
  // Sets the Azure region for this deployment.
  location: location
  // Passes metadata applied to deployed resources.
  tags: appTags
}

// The continuous publisher uses this identity for SQL outbox access and queue sending.
resource outboxPublisherIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2024-11-30' = {
  // Identifies this Azure resource within its deployment scope.
  name: 'mortgage-demo-env-outbox-publisher'
  // Sets the Azure region for this deployment.
  location: location
  // Passes metadata applied to deployed resources.
  tags: appTags
}

// The notification worker uses this identity to receive events and access its SQL database.
resource notificationsIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2024-11-30' = {
  // Identifies this Azure resource within its deployment scope.
  name: 'mortgage-demo-env-notifications'
  // Sets the Azure region for this deployment.
  location: location
  // Passes metadata applied to deployed resources.
  tags: appTags
}

// A distinct scaler identity reads Service Bus metrics. It receives a powerful
// namespace-scoped role and is configured below as unavailable to containers.
resource notificationsScalerIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2024-11-30' = {
  // Identifies this Azure resource within its deployment scope.
  name: 'mortgage-demo-env-notifications-scaler'
  // Sets the Azure region for this deployment.
  location: location
  // Passes metadata applied to deployed resources.
  tags: appTags
}

// Deploy the companion template in this group to create the public Service Bus
// namespace, queue and scoped roles using the identities defined here.
module notifications './notifications.bicep' = {
  // Identifies this Azure resource within its deployment scope.
  name: 'mortgage-notifications'
  // Passes inputs to the nested deployment.
  params: {
    namespaceName: serviceBusNamespaceName
    // Sets the Azure region for this deployment.
    location: location
    // Passes name of the managed identity used by the outbox publisher.
    outboxPublisherIdentityName: outboxPublisherIdentity.name
    // Passes the Mortgage API identity for wake-up signal permissions.
    mortgagesIdentityName: mortgagesIdentity.name
    // Passes name of the managed identity used by the notification worker.
    notificationsIdentityName: notificationsIdentity.name
    // Passes name of the managed identity used by the notification scaler.
    notificationsScalerIdentityName: notificationsScalerIdentity.name
  }
}

// Products API uses this identity for its own SQL database.
resource productsIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2024-11-30' = {
  // Identifies this Azure resource within its deployment scope.
  name: 'mortgage-demo-env-products'
  // Sets the Azure region for this deployment.
  location: location
  // Passes metadata applied to deployed resources.
  tags: appTags
}

// Customer web uses this identity for session SQL, protection keys and API tokens.
resource customerSessionsIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2024-11-30' = {
  // Identifies this Azure resource within its deployment scope.
  name: 'mortgage-demo-env-customer-sessions'
  // Sets the Azure region for this deployment.
  location: location
  // Passes metadata applied to deployed resources.
  tags: appTags
}

// The short-lived bootstrap job uses this SQL administrator identity to set up
// databases and runtime users; normal app identities do not run migrations.
resource bootstrapIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2024-11-30' = {
  // Identifies this Azure resource within its deployment scope.
  name: 'mortgage-demo-env-bootstrap'
  // Sets the Azure region for this deployment.
  location: location
  // Passes metadata applied to deployed resources.
  tags: appTags
}

// Staff web uses this identity for its own Data Protection key container.
resource staffIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2024-11-30' = {
  // Identifies this Azure resource within its deployment scope.
  name: 'mortgage-demo-env-staff'
  // Sets the Azure region for this deployment.
  location: location
  // Passes metadata applied to deployed resources.
  tags: appTags
}

// Grant the pull identity AcrPull on this registry, rather than at group scope.
resource imagePullRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  // Identifies this Azure resource within its deployment scope.
  name: guid(registry.id, imagePullIdentity.id, acrPullRoleDefinitionId)
  // Limits the role assignment to this resource.
  scope: registry
  // Configures the settings for this resource or entry.
  properties: {
	// Selects the Azure role granted by this assignment.
	roleDefinitionId: acrPullRoleDefinitionId
	// Identifies the directory principal receiving the role.
	principalId: imagePullIdentity.properties.principalId
	// Specifies the type of directory principal.
	principalType: 'ServicePrincipal'
  }
}

// Create the Blob account for documents and two independent web-app key stores.
// Public access and shared keys are disabled; private networking, HTTPS, TLS
// and managed identities protect access. Standard LRS is locally redundant.
resource documentStorage 'Microsoft.Storage/storageAccounts@2026-09-01' = {
  // Identifies this Azure resource within its deployment scope.
  name: documentStorageAccountName
  // Sets the Azure region for this deployment.
  location: location
  // Selects the resource service tier and capacity.
  sku: {
	// Selects the resource SKU.
	name: 'Standard_LRS'
  }
  // Selects the Azure resource variant.
  kind: 'StorageV2'
  // Configures the settings for this resource or entry.
  properties: {
	// Selects the default storage access tier.
	accessTier: 'Hot'
	// Controls anonymous access to blobs.
	allowBlobPublicAccess: false
	// Controls storage account key authentication.
	allowSharedKeyAccess: false
	// Sets the minimum accepted TLS version.
	minimumTlsVersion: 'TLS1_2'
	// Controls access through the public service endpoint.
	publicNetworkAccess: 'Disabled'
	// Restricts storage requests to HTTPS.
	supportsHttpsTrafficOnly: true
  }
  // Passes metadata applied to deployed resources.
  tags: appTags
}

// Store mortgage documents in their own non-public container.
resource documentContainer 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01' = {
  // Identifies this Azure resource within its deployment scope.
  name: '${documentStorage.name}/default/mortgage-documents'
  // Configures the settings for this resource or entry.
  properties: {
	// Controls anonymous access to the blob container.
	publicAccess: 'None'
  }
}

// Store customer web's Data Protection keys separately so sessions and cookies
// can be decrypted across replicas and restarts.
resource dataProtectionContainer 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01' = {
  // Identifies this Azure resource within its deployment scope.
  name: '${documentStorage.name}/default/data-protection'
  // Configures the settings for this resource or entry.
  properties: {
	// Controls anonymous access to the blob container.
	publicAccess: 'None'
  }
}

// Keep staff web's Data Protection keys in a different non-public container.
resource staffDataProtectionContainer 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01' = {
  // Identifies this Azure resource within its deployment scope.
  name: '${documentStorage.name}/default/staff-data-protection'
  // Configures the settings for this resource or entry.
  properties: {
    // Controls anonymous access to the blob container.
    publicAccess: 'None'
  }
}

// Grant the Mortgage API identity Blob read/write access only to documents.
// The role assignment name is deterministic so redeployment is repeatable.
resource documentStorageRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  // Identifies this Azure resource within its deployment scope.
  name: guid(documentContainer.id, mortgagesIdentity.id, 'Storage Blob Data Contributor')
  // Limits the role assignment to this resource.
  scope: documentContainer
  // Configures the settings for this resource or entry.
  properties: {
	// Selects the Azure role granted by this assignment.
	roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', 'ba92f5b4-2d11-453d-a403-e96b0029c9fe')
	// Identifies the directory principal receiving the role.
	principalId: mortgagesIdentity.properties.principalId
	// Specifies the type of directory principal.
	principalType: 'ServicePrincipal'
  }
}

// Grant customer web Blob read/write access only to its own key container.
resource dataProtectionStorageRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  // Identifies this Azure resource within its deployment scope.
  name: guid(dataProtectionContainer.id, customerSessionsIdentity.id, 'Storage Blob Data Contributor')
  // Limits the role assignment to this resource.
  scope: dataProtectionContainer
  // Configures the settings for this resource or entry.
  properties: {
	// Selects the Azure role granted by this assignment.
	roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', 'ba92f5b4-2d11-453d-a403-e96b0029c9fe')
	// Identifies the directory principal receiving the role.
	principalId: customerSessionsIdentity.properties.principalId
	// Specifies the type of directory principal.
	principalType: 'ServicePrincipal'
  }
}

// Grant staff web Blob read/write access only to its own key container.
resource staffDataProtectionStorageRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  // Identifies this Azure resource within its deployment scope.
  name: guid(staffDataProtectionContainer.id, staffIdentity.id, 'Storage Blob Data Contributor')
  // Limits the role assignment to this resource.
  scope: staffDataProtectionContainer
  // Configures the settings for this resource or entry.
  properties: {
    // Selects the Azure role granted by this assignment.
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', 'ba92f5b4-2d11-453d-a403-e96b0029c9fe')
    // Identifies the directory principal receiving the role.
    principalId: staffIdentity.properties.principalId
    // Specifies the type of directory principal.
    principalType: 'ServicePrincipal'
  }
}

// Create or update the logical SQL server with public access disabled and TLS
// 1.2 minimum. On first creation, union adds the bootstrap Entra administrator;
// on later deployments it omits creation-only settings.
resource sqlServer 'Microsoft.Sql/servers@2023-08-01' = {
  // Identifies this Azure resource within its deployment scope.
  name: sqlServerName
  // Sets the Azure region for this deployment.
  location: location
  // Configures the settings for this resource or entry.
  properties: union({
    // Controls access through the public service endpoint.
    publicNetworkAccess: 'Disabled'
    // Sets the minimum SQL connection TLS version.
    minimalTlsVersion: '1.2'
  }, createSqlServer ? {
    // Configures the SQL directory administrator.
    administrators: {
      // Selects the directory-based administrator type.
      administratorType: 'ActiveDirectory'
      // Specifies the type of directory principal.
      principalType: 'Application'
      // Uses the managed identity name as SQL administrator login.
      login: bootstrapIdentity.name
      // Identifies the SQL administrator in the directory.
      sid: bootstrapIdentity.properties.principalId
      // Identifies the directory tenant for the SQL administrator.
      tenantId: tenant().tenantId
      // Requires directory authentication for SQL.
      azureADOnlyAuthentication: true
    }
  } : {})
  // Passes metadata applied to deployed resources.
  tags: appTags
}

// Configure the bootstrap identity as the server's Entra administrator, so
// the private bootstrap job can create database users and apply migrations.
resource sqlEntraAdmin 'Microsoft.Sql/servers/administrators@2022-05-01-preview' = {
  // Places this child resource under its parent.
  parent: sqlServer
  // Identifies this Azure resource within its deployment scope.
  name: 'ActiveDirectory'
  // Configures the settings for this resource or entry.
  properties: {
	// Selects the directory-based administrator type.
	administratorType: 'ActiveDirectory'
	// Uses the managed identity name as SQL administrator login.
	login: bootstrapIdentity.name
	// Identifies the SQL administrator in the directory.
	sid: bootstrapIdentity.properties.principalId
	// Identifies the directory tenant for the SQL administrator.
	tenantId: tenant().tenantId
  }
}

// Require Entra authentication instead of SQL passwords. Wait until the Entra
// administrator above exists before enabling this server setting.
resource sqlEntraOnly 'Microsoft.Sql/servers/azureADOnlyAuthentications@2022-05-01-preview' = {
  // Places this child resource under its parent.
  parent: sqlServer
  // Identifies this Azure resource within its deployment scope.
  name: 'Default'
  // Configures the settings for this resource or entry.
  properties: {
	// Requires directory authentication for SQL.
	azureADOnlyAuthentication: true
  }
  // Orders this deployment after the listed resources.
  dependsOn: [
	sqlEntraAdmin
  ]
}

// Give the SQL server a private address in the endpoint subnet; applications
// connect through this endpoint rather than through the public internet.
resource sqlPrivateEndpoint 'Microsoft.Network/privateEndpoints@2024-05-01' = {
  // Identifies this Azure resource within its deployment scope.
  name: 'pe-pd-mortgage-sql'
  // Sets the Azure region for this deployment.
  location: location
  // Configures the settings for this resource or entry.
  properties: {
    customNetworkInterfaceName: 'nic-pd-mortgage-sql'
    // Places the private endpoint in the endpoint subnet.
    subnet: { /* References the Azure resource used by this configuration. */ id: privateEndpointSubnet.id }
    // Connects the endpoint to its target Azure service.
    privateLinkServiceConnections: [
      {
        // Names the private-link connection.
        name: 'sql'
        // Configures the settings for this resource or entry.
        properties: {
          // References the service exposed through private link.
          privateLinkServiceId: sqlServer.id
          // Selects the target private-link subresource.
          groupIds: ['sqlServer']
        }
      }
    ]
  }
  // Passes metadata applied to deployed resources.
  tags: appTags
}

// Connect the SQL endpoint to the SQL private DNS zone so Azure manages the
// endpoint's private DNS record.
resource sqlPrivateDnsGroup 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2024-05-01' = {
  // Places this child resource under its parent.
  parent: sqlPrivateEndpoint
  // Identifies this Azure resource within its deployment scope.
  name: 'default'
  // Configures the settings for this resource or entry.
  properties: {
    // Connects the private endpoint to its DNS zones.
    privateDnsZoneConfigs: [
      {
        // Names the private DNS zone configuration.
        name: 'sql'
        // Configures the settings for this resource or entry.
        properties: { /* References the zone for private endpoint records. */ privateDnsZoneId: sqlPrivateDns.id }
      }
    ]
  }
}

// Give the Blob service a private address in the same endpoint subnet. The
// explicit dependency serializes endpoint creation to avoid network conflicts.
resource blobPrivateEndpoint 'Microsoft.Network/privateEndpoints@2024-05-01' = {
  // Identifies this Azure resource within its deployment scope.
  name: 'pe-pd-mortgage-blob'
  // Sets the Azure region for this deployment.
  location: location
  // Configures the settings for this resource or entry.
  properties: {
    customNetworkInterfaceName: 'nic-pd-mortgage-blob'
    // Places the private endpoint in the endpoint subnet.
    subnet: { /* References the Azure resource used by this configuration. */ id: privateEndpointSubnet.id }
    // Connects the endpoint to its target Azure service.
    privateLinkServiceConnections: [
      {
        // Names the private-link connection.
        name: 'blob'
        // Configures the settings for this resource or entry.
        properties: {
          // References the service exposed through private link.
          privateLinkServiceId: documentStorage.id
          // Selects the target private-link subresource.
          groupIds: ['blob']
        }
      }
    ]
  }
  // Passes metadata applied to deployed resources.
  tags: appTags
  // Orders this deployment after the listed resources.
  dependsOn: [
    sqlPrivateEndpoint
  ]
}

// Connect the Blob endpoint to its private DNS zone for name resolution.
resource blobPrivateDnsGroup 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2024-05-01' = {
  // Places this child resource under its parent.
  parent: blobPrivateEndpoint
  // Identifies this Azure resource within its deployment scope.
  name: 'default'
  // Configures the settings for this resource or entry.
  properties: {
    // Connects the private endpoint to its DNS zones.
    privateDnsZoneConfigs: [
      {
        // Names the private DNS zone configuration.
        name: 'blob'
        // Configures the settings for this resource or entry.
        properties: { /* References the zone for private endpoint records. */ privateDnsZoneId: blobPrivateDns.id }
      }
    ]
  }
}

// Store applications, audit history and outbox records in the Mortgage database.
// Each database below requests General Purpose serverless, 0.5-2 vCores, 32 GiB,
// local backup redundancy and the free offer. AutoPause here applies when the
// free allowance is exhausted: the database is unavailable until it resets.
// Free-offer eligibility and actual charges depend on the subscription.
resource mortgagesDatabase 'Microsoft.Sql/servers/databases@2023-08-01' = {
  // Places this child resource under its parent.
  parent: sqlServer
  // Identifies this Azure resource within its deployment scope.
  name: 'sqldb-mortgages'
  // Sets the Azure region for this deployment.
  location: location
  // Selects the resource service tier and capacity.
  sku: {
	// Selects the resource SKU.
	name: 'GP_S_Gen5'
	// Selects the resource service tier.
	tier: 'GeneralPurpose'
	// Selects the SQL compute hardware generation.
	family: 'Gen5'
	// Sets the provisioned compute capacity.
	capacity: 2
  }
  // Configures the settings for this resource or entry.
  properties: {
	// Controls use of the SQL free allowance.
	useFreeLimit: true
	// Chooses what happens when the free SQL allowance is exhausted.
	freeLimitExhaustionBehavior: 'AutoPause'
	// Limits the maximum database storage size.
	maxSizeBytes: 34359738368
	// Selects the redundancy of SQL backups.
	requestedBackupStorageRedundancy: 'Local'
	// Sets the minimum serverless SQL compute capacity.
	minCapacity: json('0.5')
  }
  // Passes metadata applied to deployed resources.
  tags: appTags
}

// Keep the product catalog in its own database, with the same serverless and
// free-offer settings as mortgages. Its migration history is independent.
resource productsDatabase 'Microsoft.Sql/servers/databases@2023-08-01' = {
  // Places this child resource under its parent.
  parent: sqlServer
  // Identifies this Azure resource within its deployment scope.
  name: 'sqldb-products'
  // Sets the Azure region for this deployment.
  location: location
  // Selects the resource service tier and capacity.
  sku: {
	// Selects the resource SKU.
	name: 'GP_S_Gen5'
	// Selects the resource service tier.
	tier: 'GeneralPurpose'
	// Selects the SQL compute hardware generation.
	family: 'Gen5'
	// Sets the provisioned compute capacity.
	capacity: 2
  }
  // Configures the settings for this resource or entry.
  properties: {
	// Controls use of the SQL free allowance.
	useFreeLimit: true
	// Chooses what happens when the free SQL allowance is exhausted.
	freeLimitExhaustionBehavior: 'AutoPause'
	// Limits the maximum database storage size.
	maxSizeBytes: 34359738368
	// Selects the redundancy of SQL backups.
	requestedBackupStorageRedundancy: 'Local'
	// Sets the minimum serverless SQL compute capacity.
	minCapacity: json('0.5')
  }
  // Passes metadata applied to deployed resources.
  tags: appTags
}

// Keep customer web session data in a separate database with the same settings;
// this prevents the web app from needing direct access to mortgage data.
resource customerSessionsDatabase 'Microsoft.Sql/servers/databases@2023-08-01' = {
  // Places this child resource under its parent.
  parent: sqlServer
  // Identifies this Azure resource within its deployment scope.
  name: 'sqldb-customer-sessions'
  // Sets the Azure region for this deployment.
  location: location
  // Selects the resource service tier and capacity.
  sku: {
    // Selects the resource SKU.
    name: 'GP_S_Gen5'
    // Selects the resource service tier.
    tier: 'GeneralPurpose'
    // Selects the SQL compute hardware generation.
    family: 'Gen5'
    // Sets the provisioned compute capacity.
    capacity: 2
  }
  // Configures the settings for this resource or entry.
  properties: {
    // Controls use of the SQL free allowance.
    useFreeLimit: true
    // Chooses what happens when the free SQL allowance is exhausted.
    freeLimitExhaustionBehavior: 'AutoPause'
    // Limits the maximum database storage size.
    maxSizeBytes: 34359738368
    // Selects the redundancy of SQL backups.
    requestedBackupStorageRedundancy: 'Local'
    // Sets the minimum serverless SQL compute capacity.
    minCapacity: json('0.5')
  }
  // Passes metadata applied to deployed resources.
  tags: appTags
}

// Keep the worker's simulated notification and deduplication records in a fourth
// database with the same settings. The worker does not send actual email.
resource notificationsDatabase 'Microsoft.Sql/servers/databases@2023-08-01' = {
  // Places this child resource under its parent.
  parent: sqlServer
  // Identifies this Azure resource within its deployment scope.
  name: 'sqldb-notifications'
  // Sets the Azure region for this deployment.
  location: location
  // Selects the resource service tier and capacity.
  sku: {
    // Selects the resource SKU.
    name: 'GP_S_Gen5'
    // Selects the resource service tier.
    tier: 'GeneralPurpose'
    // Selects the SQL compute hardware generation.
    family: 'Gen5'
    // Sets the provisioned compute capacity.
    capacity: 2
  }
  // Configures the settings for this resource or entry.
  properties: {
    // Controls use of the SQL free allowance.
    useFreeLimit: true
    // Chooses what happens when the free SQL allowance is exhausted.
    freeLimitExhaustionBehavior: 'AutoPause'
    // Limits the maximum database storage size.
    maxSizeBytes: 34359738368
    // Selects the redundancy of SQL backups.
    requestedBackupStorageRedundancy: 'Local'
    // Sets the minimum serverless SQL compute capacity.
    minCapacity: json('0.5')
  }
  // Passes metadata applied to deployed resources.
  tags: appTags
}

// Collect Container Apps logs here for troubleshooting. Retention is 30 days
// and the per-GB plan can incur ingestion charges.
resource logWorkspace 'Microsoft.OperationalInsights/workspaces@2026-03-01' = {
  // Identifies this Azure resource within its deployment scope.
  name: 'log-pd-mortgage-prototype'
  // Sets the Azure region for this deployment.
  location: location
  // Configures the settings for this resource or entry.
  properties: {
	// Sets how long the workspace retains logs.
	retentionInDays: 30
	// Selects the resource service tier and capacity.
	sku: {
	  // Selects the resource SKU.
	  name: 'PerGB2018'
	}
  }
  // Passes metadata applied to deployed resources.
  tags: appTags
}

// Only when apps are deployed and an email is supplied, define where Azure
// Monitor sends alerts. The condition does not delete a previously created group.
resource alertActionGroup 'Microsoft.Insights/actionGroups@2023-01-01' = if (deployAlerts && !empty(alertEmail)) {
  // Identifies this Azure resource within its deployment scope.
  name: 'ag-pd-mortgage-alerts'
  // Sets the Azure region for this deployment.
  location: 'Global'
  // Configures the settings for this resource or entry.
  properties: {
    // Controls whether this feature is active.
    enabled: true
    // Sets the short identifier used in notifications.
    groupShortName: 'mortgages'
    // Defines email recipients for the action group.
    emailReceivers: [
      {
        // Names the alert email receiver.
        name: 'operator'
        // Supplies the recipient address for notifications.
        emailAddress: alertEmail
        // Controls use of the common alert notification schema.
        useCommonAlertSchema: true
      }
    ]
  }
  // Passes metadata applied to deployed resources.
  tags: appTags
}

// Optionally check workspace logs every five minutes and email the action group
// when more than four matching HTTP 5xx log entries occur in a five-minute
// window. This paid alert depends on log ingestion and is not an uptime monitor.
resource serverErrorAlert 'Microsoft.Insights/scheduledQueryRules@2023-12-01' = if (deployAlerts && !empty(alertEmail)) {
  // Identifies this Azure resource within its deployment scope.
  name: 'alert-pd-mortgage-server-errors'
  // Sets the Azure region for this deployment.
  location: location
  // Selects the Azure resource variant.
  kind: 'LogAlert'
  // Configures the settings for this resource or entry.
  properties: {
    // Sets the human-readable alert title.
    displayName: 'Mortgage demo: repeated HTTP server errors'
    // Explains the alert condition to operators.
    description: 'More than four HTTP 5xx responses across the apps within five minutes.'
    // Controls whether this feature is active.
    enabled: true
    // Sets the alert severity level.
    severity: 2
    // Sets how often the alert query runs.
    evaluationFrequency: 'PT5M'
    // Sets the time window evaluated by the alert.
    windowSize: 'PT5M'
    // Selects the resources queried by the alert.
    scopes: [logWorkspace.id]
    // Controls validation of the scheduled alert query.
    skipQueryValidation: true
    // Defines the conditions that trigger the alert.
    criteria: {
      // Combines the alert conditions.
      allOf: [
        {
          // Counts server errors from the application logs.
          query: '''
ContainerAppConsoleLogs_CL
| where Log_s contains "HTTP " and Log_s matches regex @"returned 5[0-9]{2} in "
'''
          // Selects how alert query results are aggregated.
          timeAggregation: 'Count'
          // Selects the comparison used against the threshold.
          operator: 'GreaterThan'
          // Sets the value that triggers the alert comparison.
          threshold: 4
          // Sets the evaluation failures required to alert.
          failingPeriods: {
            // Sets the number of periods considered for alerting.
            numberOfEvaluationPeriods: 1
            // Sets how many evaluation periods must fail.
            minFailingPeriodsToAlert: 1
          }
        }
      ]
    }
    // Configures the actions taken when the alert fires.
    actions: {
      // Routes matching alerts to these action groups.
      actionGroups: [alertActionGroup!.id]
    }
  }
  // Passes metadata applied to deployed resources.
  tags: appTags
}

// Host all Container Apps in one VNet-integrated environment. Only apps with
// external ingress (the two web apps) receive public HTTPS endpoints; APIs use
// internal ingress and are reachable only from this environment.
resource containerEnvironment 'Microsoft.App/managedEnvironments@2026-07-01' = {
  // Identifies this Azure resource within its deployment scope.
  name: containerAppEnvironmentName
  // Sets the Azure region for this deployment.
  location: location
  // Configures the settings for this resource or entry.
  properties: {
    // Defines compute profiles available to the environment.
    workloadProfiles: [
      {
        // Names the environment compute profile.
        name: 'Consumption'
        // Selects the compute profile type.
        workloadProfileType: 'Consumption'
      }
    ]
    // Configures networking for the managed environment.
    vnetConfiguration: {
      // Places environment infrastructure in the delegated subnet.
      infrastructureSubnetId: appSubnet.id
      // Controls whether the environment uses internal networking.
      internal: false
    }
	// Configures where application logs are sent.
	appLogsConfiguration: {
	  // Selects the destination for application logs.
	  destination: 'log-analytics'
	  // Connects the environment to its log workspace.
	  logAnalyticsConfiguration: {
		// Connects logs to the workspace customer identifier.
		customerId: logWorkspace.properties.customerId
		// Authenticates log ingestion to the workspace.
		sharedKey: logWorkspace.listKeys().primarySharedKey
	  }
	}
  }
  // Passes metadata applied to deployed resources.
  tags: appTags
  // Orders this deployment after the listed resources.
  dependsOn: [
    blobPrivateEndpoint
  ]
}

// Return the registry login host so app templates and build scripts can form image references.
// Returns the registry hostname used to pull workload images.
output registryServer string = registry.properties.loginServer
// Return resource IDs for attaching the pull identity and shared environment to apps.
// Returns the deployment’s image pull identity id for downstream use.
output imagePullIdentityId string = imagePullIdentity.id
// Returns the resource ID of the shared Container Apps environment.
output environmentId string = containerEnvironment.id
// Return client IDs used by runtime configuration to select each managed identity.
// Returns the client ID of the managed identity used by the Mortgage API.
output mortgagesIdentityClientId string = mortgagesIdentity.properties.clientId
// Returns the client ID of the managed identity used by the outbox publisher.
output outboxPublisherIdentityClientId string = outboxPublisherIdentity.properties.clientId
// Returns the client ID of the managed identity used by the Products API.
output productsIdentityClientId string = productsIdentity.properties.clientId
// Returns the client ID of the managed identity used by the customer sessions.
output customerSessionsIdentityClientId string = customerSessionsIdentity.properties.clientId
// Returns the client ID of the managed identity used by the notification worker.
output notificationsIdentityClientId string = notificationsIdentity.properties.clientId
// Returns the client ID of the managed identity used by the database bootstrap job.
output bootstrapIdentityClientId string = bootstrapIdentity.properties.clientId
// Returns the client ID of the managed identity used by the staff web app.
output staffIdentityClientId string = staffIdentity.properties.clientId
// Return the private SQL server host for encrypted managed-identity connections.
// Returns the sQL server hostname used by database clients.
output sqlServerFqdn string = sqlServer.properties.fullyQualifiedDomainName
// Return Service Bus connection details from the notifications module.
// Returns the service Bus namespace hostname used by messaging clients.
output serviceBusFqdn string = notifications.outputs.fullyQualifiedNamespace
// Returns the service Bus namespace name used by the scaler.
output serviceBusName string = notifications.outputs.namespaceName
// Returns the queue name used for submission notifications.
output serviceBusQueueName string = notifications.outputs.queueName
// Returns the deployment’s service bus queue id for downstream use.
output serviceBusQueueId string = notifications.outputs.queueId
// Return stable Azure resource names for the bootstrap job's SQL user setup.
// Returns the name of the managed identity used by the Mortgage API.
output mortgagesIdentityName string = mortgagesIdentity.name
// Returns the name of the managed identity used by the outbox publisher.
output outboxPublisherIdentityName string = outboxPublisherIdentity.name
// Returns the name of the managed identity used by the Products API.
output productsIdentityName string = productsIdentity.name
// Returns the name of the managed identity used by the customer sessions.
output customerSessionsIdentityName string = customerSessionsIdentity.name
// Returns the name of the managed identity used by the notification worker.
output notificationsIdentityName string = notificationsIdentity.name
// Return Entra principal IDs used by scripts to verify API-role assignments and SQL setup.
// Returns the deployment’s mortgages identity principal id for downstream use.
output mortgagesIdentityPrincipalId string = mortgagesIdentity.properties.principalId
// Returns the deployment’s outbox publisher identity principal id for downstream use.
output outboxPublisherIdentityPrincipalId string = outboxPublisherIdentity.properties.principalId
// Returns the deployment’s customer sessions identity principal id for downstream use.
output customerSessionsIdentityPrincipalId string = customerSessionsIdentity.properties.principalId
// Returns the deployment’s notifications identity principal id for downstream use.
output notificationsIdentityPrincipalId string = notificationsIdentity.properties.principalId
// Return the scaler identity resource ID to configure it on the worker's KEDA rule.
// Returns the resource ID of the managed identity used by the notification scaler.
output notificationsScalerIdentityId string = notificationsScalerIdentity.id
// Return user-assigned identity resource IDs for app and bootstrap module attachments.
// Returns the resource ID of the managed identity used by the notification worker.
output notificationsIdentityId string = notificationsIdentity.id
// Returns the resource ID of the managed identity used by the outbox publisher.
output outboxPublisherIdentityId string = outboxPublisherIdentity.id
// Returns the resource ID of the managed identity used by the customer sessions.
output customerSessionsIdentityId string = customerSessionsIdentity.id
// Returns the resource ID of the managed identity used by the Mortgage API.
output mortgagesIdentityId string = mortgagesIdentity.id
// Returns the resource ID of the managed identity used by the Products API.
output productsIdentityId string = productsIdentity.id
// Returns the resource ID of the managed identity used by the database bootstrap job.
output bootstrapIdentityId string = bootstrapIdentity.id
// Returns the resource ID of the managed identity used by the staff web app.
output staffIdentityId string = staffIdentity.id
// Return the storage account name and common tags for dependent app modules.
// Returns the storage account name used to construct blob endpoints.
output storageName string = documentStorage.name
// Returns the metadata applied to deployed resources.
output tags object = appTags
