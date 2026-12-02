targetScope = 'resourceGroup'

@description('Globally unique Key Vault name for the optional Resend demo.')
@minLength(3)
@maxLength(24)
param vaultName string

param location string = resourceGroup().location

resource vault 'Microsoft.KeyVault/vaults@2023-07-01' = {
  name: vaultName
  location: location
  tags: {
    application: 'pd-mortgages-demo'
    managedBy: 'bicep'
  }
  properties: {
    tenantId: tenant().tenantId
    sku: {
      family: 'A'
      name: 'standard'
    }
    enableRbacAuthorization: true
    accessPolicies: []
    enableSoftDelete: true
    softDeleteRetentionInDays: 90
    publicNetworkAccess: 'Enabled'
  }
}

output vaultUri string = vault.properties.vaultUri
