targetScope = 'resourceGroup'

param name string
param location string
param addressPrefix string
param tags object = {}

var subnetPrefixes = {
  app: cidrSubnet(addressPrefix, 26, 0)
  jobs: cidrSubnet(addressPrefix, 26, 1)
  privateEndpoints: cidrSubnet(addressPrefix, 26, 2)
}

resource jobsIp 'Microsoft.Network/publicIPAddresses@2024-05-01' = {
  name: '${name}-jobs-pip'
  location: location
  sku: {
    name: 'Standard'
  }
  properties: {
    publicIPAllocationMethod: 'Static'
  }
  tags: tags
}

resource jobsNat 'Microsoft.Network/natGateways@2024-05-01' = {
  name: '${name}-jobs-nat'
  location: location
  sku: {
    name: 'Standard'
  }
  properties: {
    publicIpAddresses: [
      {
        id: jobsIp.id
      }
    ]
  }
  tags: tags
}

resource vnet 'Microsoft.Network/virtualNetworks@2024-05-01' = {
  name: name
  location: location
  tags: tags
  properties: {
    addressSpace: {
      addressPrefixes: [addressPrefix]
    }
    subnets: [
      {
        name: 'app'
        properties: {
          addressPrefix: subnetPrefixes.app
          delegations: [
            {
              name: 'app-service'
              properties: {
                serviceName: 'Microsoft.Web/serverFarms'
              }
            }
          ]
        }
      }
      {
        name: 'jobs'
        properties: {
          addressPrefix: subnetPrefixes.jobs
          natGateway: {
            id: jobsNat.id
          }
          delegations: [
            {
              name: 'container-instances'
              properties: {
                serviceName: 'Microsoft.ContainerInstance/containerGroups'
              }
            }
          ]
        }
      }
      {
        name: 'private-endpoints'
        properties: {
          addressPrefix: subnetPrefixes.privateEndpoints
          privateEndpointNetworkPolicies: 'Disabled'
        }
      }
    ]
  }
}

output vnetId string = vnet.id
output appSubnetId string = resourceId('Microsoft.Network/virtualNetworks/subnets', vnet.name, 'app')
output privateEndpointSubnetId string = resourceId('Microsoft.Network/virtualNetworks/subnets', vnet.name, 'private-endpoints')
output jobsSubnetId string = resourceId('Microsoft.Network/virtualNetworks/subnets', vnet.name, 'jobs')
