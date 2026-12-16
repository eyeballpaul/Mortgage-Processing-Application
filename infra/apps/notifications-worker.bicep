// Deploy the queue consumer as a private background Container App. It records
// simulated notifications by default; optional Resend delivery has no HTTP ingress.
// Deploys this template at resource-group scope.
targetScope = 'resourceGroup'

// Registry and pull identity provide passwordless image retrieval.
// Registry hostname used to pull workload images.
param registryServer string
// Managed identity resource ID used to pull private images.
param pullIdentityId string
// Shared environment and worker runtime client ID for Entra token selection.
// Resource ID of the shared Container Apps environment.
param environmentId string
// Client ID of the managed identity used by the notification worker.
param notificationsIdentityClientId string
// Private notifications SQL host and Service Bus namespace/queue settings.
// SQL server hostname used by database clients.
param sqlServerFqdn string
// Service Bus namespace hostname used by messaging clients.
param serviceBusFqdn string
// Service Bus namespace name used by the scaler.
param serviceBusName string
// Queue name used for submission notifications.
param serviceBusQueueName string
// The scaler's attached resource ID is separate from the worker's runtime identity.
// Resource ID of the managed identity used by the notification scaler.
param notificationsScalerIdentityId string
// Resource ID of the managed identity used by the notification worker.
param notificationsIdentityId string
// Use imageTag for ordinary deployments or imageRef for an immutable digest.
// Image tag used when an immutable image reference is not supplied.
param imageTag string
// Optional immutable image reference overriding the tagged image.
param imageRef string = ''
// Common resource tags and deployment region.
// Shared metadata applied to deployed resources.
param appTags object
// Azure region in which resources are deployed.
param location string

@allowed(['simulation', 'resend'])
param notificationsMode string = 'simulation'
param resendKeyVaultSecretUri string = ''
param resendFrom string = ''
@secure()
param resendRecipient string = ''
@minValue(1)
@maxValue(100)
param resendDailyLimit int = 10

// Attach the pull, worker and scaler identities for distinct platform/runtime
// purposes; identitySettings below keeps privileged identities out of the app.
resource notificationsWorker 'Microsoft.App/containerApps@2026-07-01' = {
  // Identifies this Azure resource within its deployment scope.
  name: 'ca-pd-mortgage-notifications'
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
      '${notificationsIdentityId}': {}
      // Adds this managed identity to the assigned identity set.
      '${notificationsScalerIdentityId}': {}
    }
  }
  // Configures the settings for this resource or entry.
  properties: {
    // Use the shared environment and retain only one active worker revision.
    // Places the workload in the shared Container Apps environment.
    managedEnvironmentId: environmentId
    // Configures the platform settings for this workload.
    configuration: {
      // Limits traffic to a single active revision.
      activeRevisionsMode: 'Single'
      // Pull the container image through the dedicated registry identity.
      // Configures authenticated container image pulls.
      registries: [{ /* Identifies the container registry used for image pulls. */ server: registryServer, /* Selects the managed identity for this operation. */ identity: pullIdentityId }]
      secrets: !empty(resendKeyVaultSecretUri) && !empty(resendRecipient) ? [
        {
          name: 'resend-api-key'
          keyVaultUrl: resendKeyVaultSecretUri
          identity: notificationsIdentityId
        }
        {
          name: 'resend-demo-recipient'
          value: resendRecipient
        }
      ] : []
      // Controls how assigned identities are exposed to the workload.
      identitySettings: [
        // The platform may use these identities for scaling and image pulls,
        // but lifecycle None prevents the application container from using them.
        { /* Selects the managed identity for this operation. */ identity: notificationsScalerIdentityId, /* Controls whether the assigned identity is available to containers. */ lifecycle: 'None' }
        { /* Selects the managed identity for this operation. */ identity: pullIdentityId, /* Controls whether the assigned identity is available to containers. */ lifecycle: 'None' }
      ]
    }
    // Defines the workload containers and replica settings.
    template: {
      // Defines the containers running in the workload.
      containers: [{
        // Names the container within the workload.
        name: 'notifications-worker'
        // Prefer immutable image digests supplied by release tooling.
        // Selects the container image, preferring an immutable reference when supplied.
        image: empty(imageRef) ? '${registryServer}/notifications-worker:${imageTag}' : imageRef
        // Passes configuration and secret references to the container.
        env: concat([
          // Double underscores map to nested .NET configuration settings.
          // Select the worker identity, queue and encrypted SQL connection.
          { /* Identifies the setting for the managed identity selected by the Azure credential. */ name: 'AZURE_CLIENT_ID', /* Configures the managed identity selected by the Azure credential. */ value: notificationsIdentityClientId }
          { /* Identifies the setting for the notification processing switch. */ name: 'Notifications__Enabled', /* Configures the notification processing switch. */ value: 'true' }
          { name: 'Notifications__Mode', value: notificationsMode }
          { /* Identifies the setting for the notification messaging namespace. */ name: 'Notifications__ServiceBusNamespace', /* Configures the notification messaging namespace. */ value: serviceBusFqdn }
          { /* Identifies the setting for the notification queue. */ name: 'Notifications__QueueName', /* Configures the notification queue. */ value: serviceBusQueueName }
          { /* Identifies the setting for the notifications SQL connection. */ name: 'ConnectionStrings__notifications', /* Configures the notifications SQL connection. */ value: 'Server=tcp:${sqlServerFqdn},1433;Database=sqldb-notifications;Authentication=Active Directory Managed Identity;User Id=${notificationsIdentityClientId};Encrypt=True;TrustServerCertificate=False;Connection Timeout=30;' }
        ], notificationsMode == 'resend' ? [
          { name: 'Notifications__Resend__ApiKey', secretRef: 'resend-api-key' }
          { name: 'Notifications__Resend__From', value: resendFrom }
          { name: 'Notifications__Resend__Recipient', secretRef: 'resend-demo-recipient' }
          { name: 'Notifications__Resend__DailyLimit', value: string(resendDailyLimit) }
        ] : [])
        // A small allocation is sufficient for the prototype's simulated work.
        // Allocates compute resources to the container.
        resources: { /* Allocates CPU cores to the container. */ cpu: json('0.25'), /* Allocates memory to the container. */ memory: '0.5Gi' }
      }]
      // KEDA polls Service Bus with the scaler identity; a queued message wakes
      // the app from zero, and maxReplicas bounds prototype compute.
      // Controls replica counts and scaling behavior.
      scale: {
        // Zero replicas reduces idle compute; one active message requests a
        // replica, capped at one. This scale rule requires live Azure testing.
        // Sets the minimum number of workload replicas.
        minReplicas: 0
        // Caps the number of workload replicas.
        maxReplicas: 1
        // Defines the workload scaling triggers.
        rules: [{
          // Names the scaling rule.
          name: 'servicebus'
          // Configures the custom event-driven scaling rule.
          custom: {
            // Uses the Service Bus queue scaler.
            type: 'azure-servicebus'
            // Selects the managed identity for this operation.
            identity: notificationsScalerIdentityId
            // Provides parameters for the scaling trigger.
            metadata: {
              // Identifies the Service Bus namespace used by the scaler.
              namespace: serviceBusName
              // Selects the queue monitored by the scaler.
              queueName: serviceBusQueueName
              // Sets the queue-depth target for scaling.
              messageCount: '1'
            }
          }
        }]
      }
    }
  }
  // Passes metadata applied to deployed resources.
  tags: appTags
}
