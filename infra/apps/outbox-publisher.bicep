// Deploy the event-driven publisher that reads leased outbox rows from Mortgage
// SQL when a Service Bus wake-up arrives. This app has no ingress.
// Deploys this template at resource-group scope.
targetScope = 'resourceGroup'

// Registry host and pull identity for passwordless image retrieval.
// Registry hostname used to pull workload images.
param registryServer string
// Managed identity resource ID used to pull private images.
param pullIdentityId string
// Shared Container Apps environment and publisher runtime identity.
// Resource ID of the shared Container Apps environment.
param environmentId string
// Client ID of the managed identity used by the outbox publisher.
param outboxPublisherIdentityClientId string
// Resource ID of the managed identity used by the outbox publisher.
param outboxPublisherIdentityId string
// Private SQL host and Service Bus namespace/queue used by the publisher.
// SQL server hostname used by database clients.
param sqlServerFqdn string
// Service Bus namespace hostname used by messaging clients.
param serviceBusFqdn string
// Namespace name and scaler identity for the wake-up queue.
param serviceBusName string
// Resource ID of the managed identity used by the scaler.
param notificationsScalerIdentityId string
// Queue name used for submission notifications.
param serviceBusQueueName string
// Image selection and resource metadata.
// Image tag used when an immutable image reference is not supplied.
param imageTag string
// Optional immutable image reference overriding the tagged image.
param imageRef string = ''
// Shared metadata applied to deployed resources.
param appTags object
// Azure region in which resources are deployed.
param location string

// Create a non-ingress app with scoped SQL and queue permissions.
resource outboxPublisher 'Microsoft.App/containerApps@2026-07-01' = {
  // Identifies this Azure resource within its deployment scope.
  name: 'ca-pd-mortgage-outbox-publisher'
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
      '${outboxPublisherIdentityId}': {}
      // Attach the identity used only by the platform scaler.
      '${notificationsScalerIdentityId}': {}
    }
  }
  // Configures the settings for this resource or entry.
  properties: {
    // Place the publisher in the shared environment with a single active revision.
    // Places the workload in the shared Container Apps environment.
    managedEnvironmentId: environmentId
    // Configures the platform settings for this workload.
    configuration: {
      // Limits traffic to a single active revision.
      activeRevisionsMode: 'Single'
      // Pull the image with the registry identity, not the queue sender identity.
      // Configures authenticated container image pulls.
      registries: [{ /* Identifies the container registry used for image pulls. */ server: registryServer, /* Selects the managed identity for this operation. */ identity: pullIdentityId }]
      // Prevent the container from using the privileged scaler and pull identities.
      identitySettings: [
        { /* Identifies the scaler identity. */ identity: notificationsScalerIdentityId, /* Restricts its use to the platform. */ lifecycle: 'None' }
        { /* Identifies the registry identity. */ identity: pullIdentityId, /* Restricts its use to the platform. */ lifecycle: 'None' }
      ]
    }
    // Defines the workload containers and replica settings.
    template: {
      // Defines the containers running in the workload.
      containers: [{
        // Names the container within the workload.
        name: 'outbox-publisher'
        // Prefer the immutable digest supplied by release tooling.
        // Selects the container image, preferring an immutable reference when supplied.
        image: empty(imageRef) ? '${registryServer}/outbox-publisher:${imageTag}' : imageRef
        // Configure the publisher's Entra identity, queue destination and
        // event-driven (not run-once) processing.
        // Passes configuration and secret references to the container.
        env: [
          { /* Identifies the setting for the managed identity selected by the Azure credential. */ name: 'AZURE_CLIENT_ID', /* Configures the managed identity selected by the Azure credential. */ value: outboxPublisherIdentityClientId }
          { /* Identifies the setting for the notification processing switch. */ name: 'Notifications__Enabled', /* Configures the notification processing switch. */ value: 'true' }
          { /* Identifies the setting for the notification messaging namespace. */ name: 'Notifications__ServiceBusNamespace', /* Configures the notification messaging namespace. */ value: serviceBusFqdn }
          { /* Identifies the setting for the notification queue. */ name: 'Notifications__QueueName', /* Configures the notification queue. */ value: serviceBusQueueName }
          { /* Identifies the wake-up queue setting. */ name: 'OutboxPublisher__WakeQueueName', /* Selects the dedicated wake-up queue. */ value: 'queue-outbox-wakeups' }
          { /* Identifies the setting for the single-run mode for the outbox publisher. */ name: 'OutboxPublisher__RunOnce', /* Configures the single-run mode for the outbox publisher. */ value: 'false' }
          { /* Identifies the setting for the mortgages SQL connection. */ name: 'ConnectionStrings__mortgages', /* Configures the mortgages SQL connection. */ value: 'Server=tcp:${sqlServerFqdn},1433;Database=sqldb-mortgages;Authentication=Active Directory Managed Identity;User Id=${outboxPublisherIdentityClientId};Encrypt=True;TrustServerCertificate=False;Connection Timeout=30;' }
        ]
        // Keep resource use small while leaving enough memory for the .NET worker.
        // Allocates compute resources to the container.
        resources: { /* Allocates CPU cores to the container. */ cpu: json('0.25'), /* Allocates memory to the container. */ memory: '0.5Gi' }
      }]
      // Controls replica counts and scaling behavior.
      scale: {
        // The Service Bus scaler wakes one replica when a signal arrives.
        // Sets the minimum number of workload replicas.
        minReplicas: 0
        // Caps the number of workload replicas.
        maxReplicas: 1
        // Defines the event that wakes the publisher.
        rules: [{
          // Names the scaling rule.
          name: 'queue-outbox-wakeups'
          // Configures Service Bus queue-based scaling.
          custom: {
            // Selects the Service Bus scaler.
            type: 'azure-servicebus'
            // Selects the platform-only scaler identity.
            identity: notificationsScalerIdentityId
            // Supplies the namespace and queue to monitor.
            metadata: {
              // Identifies the namespace.
              namespace: serviceBusName
              // Identifies the wake-up queue.
              queueName: 'queue-outbox-wakeups'
              // A single message triggers scaling.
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

// Independently drain missed wake-ups every hour, using the same scoped identity
// and immutable image as the event-driven publisher.
resource outboxRecovery 'Microsoft.App/jobs@2025-01-01' = {
  name: 'job-pd-mortgage-outbox-recovery'
  location: location
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${pullIdentityId}': {}
      '${outboxPublisherIdentityId}': {}
    }
  }
  properties: {
    environmentId: environmentId
    workloadProfileName: 'Consumption'
    configuration: {
      triggerType: 'Schedule'
      replicaTimeout: 1200
      replicaRetryLimit: 0
      scheduleTriggerConfig: {
        cronExpression: '0 * * * *'
        parallelism: 1
        replicaCompletionCount: 1
      }
      registries: [{ server: registryServer, identity: pullIdentityId }]
      identitySettings: [{ identity: pullIdentityId, lifecycle: 'None' }]
    }
    template: {
      containers: [{
        name: 'outbox-recovery'
        image: empty(imageRef) ? '${registryServer}/outbox-publisher:${imageTag}' : imageRef
        env: [
          { name: 'AZURE_CLIENT_ID', value: outboxPublisherIdentityClientId }
          { name: 'Notifications__Enabled', value: 'true' }
          { name: 'Notifications__ServiceBusNamespace', value: serviceBusFqdn }
          { name: 'Notifications__QueueName', value: serviceBusQueueName }
          { name: 'OutboxPublisher__RunOnce', value: 'true' }
          { name: 'ConnectionStrings__mortgages', value: 'Server=tcp:${sqlServerFqdn},1433;Database=sqldb-mortgages;Authentication=Active Directory Managed Identity;User Id=${outboxPublisherIdentityClientId};Encrypt=True;TrustServerCertificate=False;Connection Timeout=30;' }
        ]
        resources: { cpu: json('0.25'), memory: '0.5Gi' }
      }]
    }
  }
  tags: appTags
}

// Return the deterministic Container App name for deployment scripts.
// Returns the name assigned to this Container App.
output appName string = outboxPublisher.name
