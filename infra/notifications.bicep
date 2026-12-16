// This module describes Service Bus resources in the selected resource group.
// main.bicep calls it during full deployment; the existing-app script can also
// deploy it separately. The namespace has a public endpoint, not a private one.
// Deploys this template at resource-group scope.
targetScope = 'resourceGroup'

// Create the namespace in the group's region unless the caller supplies one.
@description('Azure region for the Service Bus namespace.')
// Azure region in which resources are deployed.
param location string = resourceGroup().location

// The caller supplies the existing publisher identity name for sender access.
@description('User-assigned managed identity used by the event-driven outbox publisher.')
// Name of the managed identity used by the outbox publisher.
param outboxPublisherIdentityName string

// Name of the Mortgage API identity that signals newly committed outbox entries.
param mortgagesIdentityName string

// The caller supplies the existing worker identity name for receiver access.
@description('Managed identity used by the notification worker.')
// Name of the managed identity used by the notification worker.
param notificationsIdentityName string

// The caller supplies the distinct identity used by the scale rule for metrics.
@description('Managed identity used only by the Service Bus scale rule.')
// Name of the managed identity used by the notification scaler.
param notificationsScalerIdentityName string

// Derive a stable namespace name from the group ID so retries use the same
// name; Azure still requires namespace names to be globally unique.
param namespaceName string = 'mortgage-sb-${uniqueString(resourceGroup().id)}'
// Resolve Azure's built-in Service Bus Data Sender role for the publisher.
var senderRole = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '69a216fc-b8fb-44d8-bc22-1f3c2cd27a39')
// Resolve the built-in Data Receiver role for the worker.
var receiverRole = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '4f6d3b9b-027b-4f4c-9142-0e5a2a2247e0')
// Resolve Data Owner for the scaler. It is much broader than metric reading:
// it can manage entities and send/receive messages. Review the deployment guide.
var ownerRole = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '090c5cfd-751d-490a-894a-3ce6f1109419')

// Reference the publisher identity so it can send outbox events to the queue.
resource outboxPublisherIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2024-11-30' existing = {
  // Identifies this Azure resource within its deployment scope.
  name: outboxPublisherIdentityName
}

// Reference the API identity for permission to send publisher wake-ups.
resource mortgagesIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2024-11-30' existing = {
  // Identifies this Azure resource within its deployment scope.
  name: mortgagesIdentityName
}

// Reference the existing worker identity so it can receive queue messages.
resource notificationsIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2024-11-30' existing = {
  // Identifies this Azure resource within its deployment scope.
  name: notificationsIdentityName
}

// Reference the separate existing scaler identity for namespace metrics access.
resource notificationsScalerIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2024-11-30' existing = {
  // Identifies this Azure resource within its deployment scope.
  name: notificationsScalerIdentityName
}

// Create a Basic Service Bus namespace in the group. Basic has a public endpoint;
// local/SAS authentication is disabled, so callers must use Entra permissions.
// TLS 1.2 is the minimum, and usage can incur charges.
resource serviceBus 'Microsoft.ServiceBus/namespaces@2022-10-01-preview' = {
  // Identifies this Azure resource within its deployment scope.
  name: namespaceName
  // Sets the Azure region for this deployment.
  location: location
  // Selects the resource service tier and capacity.
  sku: {
    // Selects the resource SKU.
    name: 'Basic'
    // Selects the resource service tier.
    tier: 'Basic'
  }
  // Configures the settings for this resource or entry.
  properties: {
    // Controls access through the public service endpoint.
    publicNetworkAccess: 'Enabled'
    // Controls local credential authentication.
    disableLocalAuth: true
    // Sets the minimum accepted TLS version.
    minimumTlsVersion: '1.2'
  }
  // Passes metadata applied to deployed resources.
  tags: {
    // Labels the application owning this resource.
    application: 'pd-mortgages-demo'
    // Records the tool responsible for this deployment.
    managedBy: 'bicep'
  }
}

// Create the submission queue inside the namespace. Messages expire after
// 14 days and go to the dead-letter queue; repeated failures dead-letter after
// the maximum delivery count of 10. Dead letters need operator attention.
resource queue 'Microsoft.ServiceBus/namespaces/queues@2022-10-01-preview' = {
  // Places this child resource under its parent.
  parent: serviceBus
  // Identifies this Azure resource within its deployment scope.
  name: 'queue-submission-notifications'
  // Configures the settings for this resource or entry.
  properties: {
    // Limits delivery attempts before dead-lettering.
    maxDeliveryCount: 10
    // Controls dead-lettering of expired messages.
    deadLetteringOnMessageExpiration: true
    // Sets the default message retention period.
    defaultMessageTimeToLive: 'P14D'
  }
}

// Keep wake-up signals separate from the actual notification messages.
resource wakeQueue 'Microsoft.ServiceBus/namespaces/queues@2022-10-01-preview' = {
  // Places this child resource under its parent.
  parent: serviceBus
  // Identifies this Azure resource within its deployment scope.
  name: 'queue-outbox-wakeups'
  // Configures message delivery and retention.
  properties: {
    // Dead-letter repeated failures for operator inspection.
    maxDeliveryCount: 10
    // Preserve expired messages in the dead-letter queue.
    deadLetteringOnMessageExpiration: true
    // Retain wake-up signals for up to 14 days.
    defaultMessageTimeToLive: 'P14D'
  }
}

// Grant the Mortgage API identity permission to send application wake-up signals.
resource wakeSender 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  // Limits the role assignment to the wake-up queue.
  scope: wakeQueue
  // Derives a repeatable assignment name.
  name: guid(wakeQueue.id, mortgagesIdentity.id, senderRole)
  // Grants the sender role to the API identity.
  properties: {
    // Identifies the directory principal receiving the role.
    principalId: mortgagesIdentity.properties.principalId
    // Specifies the type of directory principal.
    principalType: 'ServicePrincipal'
    // Selects the Azure role granted by this assignment.
    roleDefinitionId: senderRole
  }
}

// The publisher consumes wake-up signals without access to other queues.
resource wakeReceiver 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  // Limits the role assignment to the wake-up queue.
  scope: wakeQueue
  // Derives a repeatable assignment name.
  name: guid(wakeQueue.id, outboxPublisherIdentity.id, receiverRole)
  // Grants the receiver role to the publisher identity.
  properties: {
    // Identifies the directory principal receiving the role.
    principalId: outboxPublisherIdentity.properties.principalId
    // Specifies the type of directory principal.
    principalType: 'ServicePrincipal'
    // Selects the Azure role granted by this assignment.
    roleDefinitionId: receiverRole
  }
}

// Grant the publisher identity the sender role on this queue. The deterministic
// GUID makes reapplying it repeatable; other assignments may also grant access.
resource sender 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  // Limits the role assignment to this resource.
  scope: queue
  // Identifies this Azure resource within its deployment scope.
  name: guid(queue.id, outboxPublisherIdentity.id, senderRole)
  // Configures the settings for this resource or entry.
  properties: {
    // Identifies the directory principal receiving the role.
    principalId: outboxPublisherIdentity.properties.principalId
    // Specifies the type of directory principal.
    principalType: 'ServicePrincipal'
    // Selects the Azure role granted by this assignment.
    roleDefinitionId: senderRole
  }
}

// Allow the worker identity to receive from this queue, not the whole namespace.
resource receiver 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  // Limits the role assignment to this resource.
  scope: queue
  // Identifies this Azure resource within its deployment scope.
  name: guid(queue.id, notificationsIdentity.id, receiverRole)
  // Configures the settings for this resource or entry.
  properties: {
    // Identifies the directory principal receiving the role.
    principalId: notificationsIdentity.properties.principalId
    // Specifies the type of directory principal.
    principalType: 'ServicePrincipal'
    // Selects the Azure role granted by this assignment.
    roleDefinitionId: receiverRole
  }
}

// Grant the scaler Data Owner at namespace scope for the configured KEDA
// managed-identity approach. This powerful role is broader than receiver;
// main.bicep keeps the scaler identity unavailable to application containers.
// The permission and scale-from-zero behavior still need live Azure validation.
resource scaler 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  // Limits the role assignment to this resource.
  scope: serviceBus
  // Identifies this Azure resource within its deployment scope.
  name: guid(serviceBus.id, notificationsScalerIdentity.id, ownerRole)
  // Configures the settings for this resource or entry.
  properties: {
    // Identifies the directory principal receiving the role.
    principalId: notificationsScalerIdentity.properties.principalId
    // Specifies the type of directory principal.
    principalType: 'ServicePrincipal'
    // Selects the Azure role granted by this assignment.
    roleDefinitionId: ownerRole
  }
}

// Return the namespace host without protocol, path or port: the API and worker
// the publisher and worker use it to connect with managed identities.
// Returns the deployment’s fully qualified namespace for downstream use.
output fullyQualifiedNamespace string = first(split(replace(replace(serviceBus.properties.serviceBusEndpoint, 'https://', ''), '/', ''), ':'))
// Return the short namespace name for the Container Apps scaling rule.
// Returns the deployment’s namespace name for downstream use.
output namespaceName string = serviceBus.name
// Return the queue name for publishers, consumers and the scaling rule.
// Returns the deployment’s queue name for downstream use.
output queueName string = queue.name
// Return the resource ID so deployment scripts can check legacy role assignments.
// Returns the deployment’s queue id for downstream use.
output queueId string = queue.id
