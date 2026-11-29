// Define the manually triggered Container Apps Job used to create SQL runtime
// users, apply migrations to all databases and copy historical simulation rows.
// Deploying this job does not run it; deployment scripts start and monitor it.
// Deploys this template at resource-group scope.
targetScope = 'resourceGroup'

// Registry host and pull identity let the job fetch its image without a password.
// Registry hostname used to pull workload images.
param registryServer string
// Managed identity resource ID used to pull private images.
param pullIdentityId string
// Shared Container Apps environment.
// Resource ID of the shared Container Apps environment.
param environmentId string
// Client IDs/names of the runtime identities for SQL user provisioning.
// Client ID of the managed identity used by the Mortgage API.
param mortgagesIdentityClientId string
// Client ID of the managed identity used by the Products API.
param productsIdentityClientId string
// Client ID of the managed identity used by the customer sessions.
param customerSessionsIdentityClientId string
// Client ID of the managed identity used by the notification worker.
param notificationsIdentityClientId string
// Client ID of the managed identity used by the outbox publisher.
param outboxPublisherIdentityClientId string
// Client ID selects the bootstrap identity when the job requests SQL tokens.
// Client ID of the managed identity used by the database bootstrap job.
param bootstrapIdentityClientId string
// SQL host, runtime identity names, job name and image selection.
// SQL server hostname used by database clients.
param sqlServerFqdn string
// Name of the managed identity used by the Mortgage API.
param mortgagesIdentityName string
// Name of the managed identity used by the Products API.
param productsIdentityName string
// Name of the managed identity used by the customer sessions.
param customerSessionsIdentityName string
// Name of the managed identity used by the notification worker.
param notificationsIdentityName string
// Name of the managed identity used by the outbox publisher.
param outboxPublisherIdentityName string
// Resource ID attaches the bootstrap identity that has temporary SQL admin rights.
// Resource ID of the managed identity used by the database bootstrap job.
param bootstrapIdentityId string
// Shared environment name used to derive the job name.
param environmentName string
// Image tag used when an immutable image reference is not supplied.
param imageTag string
// Optional immutable image reference overriding the tagged image.
param imageRef string = ''
// Common resource tags and Azure deployment region.
// Shared metadata applied to deployed resources.
param appTags object
// Azure region in which resources are deployed.
param location string

// Create a one-off job with no ingress. A manual trigger prevents deployments
// from accidentally running migrations until the release workflow requests it.
resource databaseBootstrap 'Microsoft.App/jobs@2025-01-01' = {
  // Identifies this Azure resource within its deployment scope.
  name: '${environmentName}-bootstrap'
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
      '${bootstrapIdentityId}': {}
    }
  }
  // Configures the settings for this resource or entry.
  properties: {
    // Run the no-ingress job in the shared Consumption environment.
    // Passes resource ID of the shared Container Apps environment.
    environmentId: environmentId
    // Selects the environment workload profile.
    workloadProfileName: 'Consumption'
    // Configures the platform settings for this workload.
    configuration: {
      // Only an explicit manual start runs this job; no schedule or event trigger is configured.
      // Selects how the job is started.
      triggerType: 'Manual'
      // Bound the runtime and disable automatic retries so operators inspect failures.
      // Limits the execution time of a job replica in seconds.
      replicaTimeout: 1800
      // Limits job replica retries after failure.
      replicaRetryLimit: 0
      // Configures the manually invoked job.
      manualTriggerConfig: {
        // Sets the number of job replicas that can run concurrently.
        parallelism: 1
        // Sets the successful replicas required for job completion.
        replicaCompletionCount: 1
      }
      // Configures authenticated container image pulls.
      registries: [
        {
          // Identifies the container registry used for image pulls.
          server: registryServer
          // Selects the managed identity for this operation.
          identity: pullIdentityId
        }
      ]
    }
    // Defines the workload containers and replica settings.
    template: {
      // Defines the containers running in the workload.
      containers: [
        {
          // Names the container within the workload.
          name: 'database-bootstrap'
          // Prefer an immutable image digest when supplied by release tooling.
          // Selects the container image, preferring an immutable reference when supplied.
          image: empty(imageRef) ? '${registryServer}/database-bootstrap:${imageTag}' : imageRef
          // Pass the SQL server and runtime identities to the job. The job
          // uses these values to create users with the intended permissions.
          // Passes command-line arguments to the container.
          args: [
            '--server'
            sqlServerFqdn
            '--mortgages-identity-name'
            mortgagesIdentityName
            '--mortgages-identity-client-id'
            mortgagesIdentityClientId
            '--products-identity-name'
            productsIdentityName
            '--products-identity-client-id'
            productsIdentityClientId
            '--customer-sessions-identity-name'
            customerSessionsIdentityName
            '--customer-sessions-identity-client-id'
            customerSessionsIdentityClientId
            '--notifications-identity-name'
            notificationsIdentityName
            '--notifications-identity-client-id'
            notificationsIdentityClientId
            '--outbox-publisher-identity-name'
            outboxPublisherIdentityName
            '--outbox-publisher-identity-client-id'
            outboxPublisherIdentityClientId
          ]
          // Passes configuration and secret references to the container.
          env: [
            // Select the temporary SQL administrator identity for Azure SDK tokens.
            { /* Identifies the setting for the managed identity selected by the Azure credential. */ name: 'AZURE_CLIENT_ID', /* Configures the managed identity selected by the Azure credential. */ value: bootstrapIdentityClientId }
          ]
          // Give the migration job more memory and CPU than the runtime workers.
          // Allocates compute resources to the container.
          resources: { /* Allocates CPU cores to the container. */ cpu: json('0.5'), /* Allocates memory to the container. */ memory: '1Gi' }
        }
      ]
    }
  }
  // Passes metadata applied to deployed resources.
  tags: appTags
}

// Return the job's deterministic name so scripts can start and inspect its execution.
// Returns the deployment’s job name for downstream use.
output jobName string = databaseBootstrap.name
