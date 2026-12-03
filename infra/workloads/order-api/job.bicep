targetScope = 'resourceGroup'

param name string
param location string
param jobsSubnetId string
param jobsIdentityId string
param registryHost string
param image string

@allowed(['migrate', 'smoke'])
param mode string

@secure()
param migrationConnection string = ''
param apiUrl string = ''
param deployment string = ''

var migrate = mode == 'migrate'

resource job 'Microsoft.ContainerInstance/containerGroups@2023-05-01' = {
  name: name
  location: location
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${jobsIdentityId}': {}
    }
  }
  properties: {
    osType: 'Linux'
    restartPolicy: 'Never'
    subnetIds: [{ id: jobsSubnetId }]
    imageRegistryCredentials: [
      {
        server: registryHost
        identity: jobsIdentityId
      }
    ]
    containers: [
      {
        name: mode
        properties: {
          image: image
          command: migrate
            ? ['dotnet', 'Commerce.Api.dll', '--migrate-only']
            : ['/usr/local/bin/smoke-order', apiUrl, 'Azure Deployment Smoke', deployment]
          environmentVariables: migrate ? [
            {
              name: 'ConnectionStrings__DefaultConnection'
              secureValue: migrationConnection
            }
          ] : []
          resources: {
            requests: {
              cpu: 1
              memoryInGB: 2
            }
          }
        }
      }
    ]
  }
}
