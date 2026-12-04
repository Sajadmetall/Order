targetScope = 'resourceGroup'

param name string
param location string
param serverFarmResourceId string
param integrationSubnetId string
param identityResourceId string
param identityClientId string
param registryLoginServer string
param containerImageTag string
param httpsOnly bool = true
param alwaysOn bool = true
param appSettings object
param tags object = {}

var configuredSettings = union(appSettings, {
  DOCKER_REGISTRY_SERVER_URL: 'https://${registryLoginServer}'
  WEBSITES_PORT: '8080'
  WEBSITES_ENABLE_APP_SERVICE_STORAGE: 'false'
  WEBSITE_WARMUP_PATH: '/health/ready'
  WEBSITE_WARMUP_STATUSES: '200'
  ASPNETCORE_ENVIRONMENT: 'Production'
})

resource webApp 'Microsoft.Web/sites@2023-12-01' = {
  name: name
  location: location
  kind: 'app,linux,container'
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${identityResourceId}': {}
    }
  }
  properties: {
    serverFarmId: serverFarmResourceId
    virtualNetworkSubnetId: integrationSubnetId
    keyVaultReferenceIdentity: identityResourceId
    publicNetworkAccess: 'Disabled'
    httpsOnly: httpsOnly
    siteConfig: {
      linuxFxVersion: 'DOCKER|${registryLoginServer}/commerce-api:${containerImageTag}'
      acrUseManagedIdentityCreds: true
      acrUserManagedIdentityID: identityClientId
      healthCheckPath: '/health/ready'
      alwaysOn: alwaysOn
      minTlsVersion: '1.2'
      ftpsState: 'Disabled'
      appSettings: [for setting in items(configuredSettings): {
        name: setting.key
        value: string(setting.value)
      }]
    }
  }
  tags: tags
}

resource scmPublishing 'Microsoft.Web/sites/basicPublishingCredentialsPolicies@2023-12-01' = {
  parent: webApp
  name: 'scm'
  properties: {
    allow: false
  }
}

resource ftpPublishing 'Microsoft.Web/sites/basicPublishingCredentialsPolicies@2023-12-01' = {
  parent: webApp
  name: 'ftp'
  properties: {
    allow: false
  }
}

output appServiceId string = webApp.id
output defaultHostName string = webApp.properties.defaultHostName
