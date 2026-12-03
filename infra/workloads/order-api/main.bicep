targetScope = 'subscription'

@description('Azure region for all regional resources.')
param location string

@description('Deployment environment name.')
@allowed([
  'dev'
  'prod'
])
param environment string

@description('Application name used for resource naming.')
param appName string = 'order-api'

@description('Tags applied to all supported resources.')
param tags object = {}

@description('Resource group configuration.')
param resourceGroup object

@description('App Service plan configuration.')
param appServicePlan object

@description('Web application configuration.')
param appService object

@description('Azure SQL Server configuration.')
param sqlServer object

@description('Azure SQL Database configuration.')
param sqlDatabase object

@description('Controls whether monitoring resources are deployed.')
param enableMonitoring bool = true

@description('Address range for this environment. Choose a /24 that does not overlap connected networks.')
param vnetAddressPrefix string

@description('Existing environment-specific RBAC Key Vault with template deployment access enabled.')
param keyVaultName string
param keyVaultResourceGroup string

@minLength(1)
param rabbitMqHost string
@minValue(1)
@maxValue(65535)
param rabbitMqPort int = 5671
param rabbitMqVirtualHost string = '/'

@description('Current release tag on infrastructure updates. Bootstrap may use an unpublished tag until the first release.')
param containerImageTag string = 'bootstrap'

var runtimeSecretNames = ['sql-app-connection', 'rabbitmq-username', 'rabbitmq-password']

resource vault 'Microsoft.KeyVault/vaults@2023-07-01' existing = {
  name: keyVaultName
  scope: az.resourceGroup(keyVaultResourceGroup)
}

module resourceGroupModule './modules/rg.bicep' = {
  name: 'rg-${uniqueString(resourceGroup.name)}'
  params: {
    name: resourceGroup.name
    location: location
    tags: union(tags, resourceGroup.tags ?? {})
  }
}

resource workloadRg 'Microsoft.Resources/resourceGroups@2024-03-01' existing = {
  name: resourceGroup.name
}

module logAnalyticsModule './modules/log-analytics.bicep' = if (enableMonitoring) {
  name: 'law-${uniqueString(resourceGroup.name, environment)}'
  scope: workloadRg
  params: {
    name: '${appName}-${environment}-law'
    location: location
    retentionInDays: 30
    tags: tags
  }
  dependsOn: [
    resourceGroupModule
  ]
}

module appInsightsModule './modules/app-insights.bicep' = if (enableMonitoring) {
  name: 'appi-${uniqueString(resourceGroup.name, environment)}'
  scope: workloadRg
  params: {
    name: '${appName}-${environment}-appi'
    location: location
    workspaceResourceId: logAnalyticsModule!.outputs.workspaceId
    tags: tags
  }
}

module appServicePlanModule './modules/app-service-plan.bicep' = {
  name: 'plan-${uniqueString(appServicePlan.name)}'
  scope: workloadRg
  params: {
    name: appServicePlan.name
    location: location
    skuName: appServicePlan.skuName
    skuTier: appServicePlan.skuTier
    capacity: appServicePlan.capacity ?? 1
    tags: tags
  }
  dependsOn: [
    resourceGroupModule
  ]
}

module sqlServerModule './modules/sql-server.bicep' = {
  name: 'sql-${uniqueString(sqlServer.name)}'
  scope: workloadRg
  params: {
    name: sqlServer.name
    location: location
    administratorLogin: vault.getSecret('sql-admin-login')
    administratorPassword: vault.getSecret('sql-admin-password')
    minimumTlsVersion: sqlServer.minimumTlsVersion ?? '1.2'
    tags: tags
  }
  dependsOn: [
    resourceGroupModule
  ]
}

module sqlDatabaseModule './modules/sql-database.bicep' = {
  name: 'sqldb-${uniqueString(sqlDatabase.name)}'
  scope: workloadRg
  params: {
    serverName: sqlServer.name
    databaseName: sqlDatabase.name
    location: location
    skuName: sqlDatabase.skuName
    maxSizeBytes: sqlDatabase.maxSizeBytes
    zoneRedundant: sqlDatabase.zoneRedundant ?? false
    tags: tags
  }
  dependsOn: [
    sqlServerModule
  ]
}

module network './modules/network.bicep' = {
  name: 'network-${environment}'
  scope: workloadRg
  params: {
    name: 'vnet-${appName}-${environment}'
    location: location
    addressPrefix: vnetAddressPrefix
    tags: tags
  }
  dependsOn: [resourceGroupModule]
}

module sqlPrivateLink './modules/private-link.bicep' = {
  name: 'sql-private-link-${environment}'
  scope: workloadRg
  params: {
    name: 'pe-${sqlServer.name}'
    location: location
    subnetId: network.outputs.privateEndpointSubnetId
    vnetId: network.outputs.vnetId
    targetId: sqlServerModule.outputs.sqlServerId
    groupId: 'sqlServer'
    privateDnsZoneName: 'privatelink${az.environment().suffixes.sqlServerHostname}'
    tags: tags
  }
}

module identity './modules/runtime-identity.bicep' = {
  name: 'runtime-identity-${environment}'
  scope: workloadRg
  params: {
    name: 'id-${appName}-${environment}'
    location: location
    tags: tags
  }
  dependsOn: [resourceGroupModule]
}

module jobsIdentity './modules/runtime-identity.bicep' = {
  name: 'jobs-identity-${environment}'
  scope: workloadRg
  params: {
    name: 'id-${appName}-${environment}-jobs'
    location: location
    tags: tags
  }
  dependsOn: [resourceGroupModule]
}

module registry './modules/container-registry.bicep' = {
  name: 'registry-${environment}'
  scope: workloadRg
  params: {
    name: 'acrcommerce${uniqueString(subscription().id, workloadRg.name)}'
    location: location
    pullPrincipalIds: [identity.outputs.principalId, jobsIdentity.outputs.principalId]
    tags: tags
  }
}

module runtimeSecrets './modules/key-vault-access.bicep' = {
  name: 'runtime-vault-access-${environment}'
  scope: az.resourceGroup(keyVaultResourceGroup)
  params: {
    vaultName: vault.name
    runtimePrincipalId: identity.outputs.principalId
    secretNames: runtimeSecretNames
  }
}

module appServiceModule './modules/app-service.bicep' = {
  name: 'app-${uniqueString(appService.name)}'
  scope: workloadRg
  params: {
    name: appService.name
    location: location
    serverFarmResourceId: appServicePlanModule.outputs.appServicePlanId
    integrationSubnetId: network.outputs.appSubnetId
    identityResourceId: identity.outputs.id
    identityClientId: identity.outputs.clientId
    registryLoginServer: registry.outputs.loginServer
    containerImageTag: containerImageTag
    httpsOnly: appService.httpsOnly ?? true
    alwaysOn: appService.alwaysOn ?? true
    appSettings: union({
      ConnectionStrings__DefaultConnection: '@Microsoft.KeyVault(VaultName=${vault.name};SecretName=${runtimeSecretNames[0]})'
      RabbitMq__Host: rabbitMqHost
      RabbitMq__Port: string(rabbitMqPort)
      RabbitMq__VirtualHost: rabbitMqVirtualHost
      RabbitMq__UseTls: 'true'
      RabbitMq__Username: '@Microsoft.KeyVault(VaultName=${vault.name};SecretName=${runtimeSecretNames[1]})'
      RabbitMq__Password: '@Microsoft.KeyVault(VaultName=${vault.name};SecretName=${runtimeSecretNames[2]})'
    }, enableMonitoring ? {
      APPLICATIONINSIGHTS_CONNECTION_STRING: appInsightsModule!.outputs.connectionString
    } : {})
    tags: tags
  }
  dependsOn: [runtimeSecrets, sqlPrivateLink, sqlDatabaseModule]
}

module appPrivateLink './modules/private-link.bicep' = {
  name: 'app-private-link-${environment}'
  scope: workloadRg
  params: {
    name: 'pe-${appService.name}'
    location: location
    subnetId: network.outputs.privateEndpointSubnetId
    vnetId: network.outputs.vnetId
    targetId: appServiceModule.outputs.appServiceId
    groupId: 'sites'
    privateDnsZoneName: 'privatelink.azurewebsites.net'
    tags: tags
  }
}

output resourceGroupName string = workloadRg.name
output appServiceName string = appService.name
output appServiceDefaultHostName string = appServiceModule.outputs.defaultHostName
output registryName string = registry.outputs.registryName
output jobsSubnetId string = network.outputs.jobsSubnetId
output jobsIdentityId string = jobsIdentity.outputs.id
output sqlServerFullyQualifiedDomainName string = sqlServerModule.outputs.fullyQualifiedDomainName
output sqlDatabaseName string = sqlDatabaseModule.outputs.sqlDatabaseName
