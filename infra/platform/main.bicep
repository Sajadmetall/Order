targetScope = 'tenant'

@description('Configuration for the management group hierarchy.')
param managementGroups array = []

module managementGroupModules './modules/management-group.bicep' = [for mg in managementGroups: {
  name: 'mg-${uniqueString(mg.name)}'
  params: {
    managementGroupName: mg.name
    displayName: mg.displayName
    parentManagementGroupId: contains(mg, 'parent') && !empty(string(mg.parent))
      ? tenantResourceId('Microsoft.Management/managementGroups', string(mg.parent))
      : ''
  }
}]

output managementGroupIds array = [for (mg, i) in managementGroups: managementGroupModules[i].outputs.managementGroupId]
