[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet('platform', 'order-api')]
    [string]$Target,

    [Parameter(Mandatory)]
    [ValidateSet('validate', 'what-if', 'deploy')]
    [string]$Action,

    [ValidateSet('dev', 'prod')]
    [string]$Environment,

    [string]$Location = 'westeurope',
    [string]$DeploymentName,
    [string]$SubscriptionId,
    [string]$PlatformParametersFile,
    [string]$KeyVaultName,
    [string]$KeyVaultResourceGroup,
    [string]$RabbitMqHost,
    [ValidateRange(1, 65535)]
    [int]$RabbitMqPort = 5671,
    [string]$RabbitMqVirtualHost = '/',
    [string]$ContainerImageTag
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot

if (-not (Get-Command az -ErrorAction SilentlyContinue)) {
    throw 'Install Azure CLI before running this script.'
}

function Invoke-AzCli {
    param([string[]]$Arguments)

    & az @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "Azure CLI failed with exit code $LASTEXITCODE."
    }
}

$verb = if ($Action -eq 'deploy') { 'create' } else { $Action }

if ($Target -eq 'platform') {
    $templateFile = Join-Path $root 'platform/main.bicep'
    $parametersFile = if ($PlatformParametersFile) {
        $PlatformParametersFile
    } else {
        Join-Path $root 'platform/params/shared.json'
    }
    $scope = @('tenant')
    $parameters = @()
    $defaultName = 'commerce-platform'
} else {
    if (-not ($Environment -and $SubscriptionId -and $KeyVaultName -and $KeyVaultResourceGroup -and $RabbitMqHost)) {
        throw 'Supply Environment, SubscriptionId, KeyVaultName, KeyVaultResourceGroup, and RabbitMqHost.'
    }

    $templateFile = Join-Path $root 'workloads/order-api/main.bicep'
    $parametersFile = Join-Path $root "workloads/order-api/params/$Environment.json"
    $scope = @('sub', '--subscription', $SubscriptionId)
    if (-not $ContainerImageTag) {
        $settings = (Get-Content -LiteralPath $parametersFile -Raw | ConvertFrom-Json).parameters
        $groupName = $settings.resourceGroup.value.name
        $appName = $settings.appService.value.name
        $groupExists = Invoke-AzCli -Arguments @(
            'group', 'exists', '--subscription', $SubscriptionId, '--name', $groupName, '--output', 'tsv'
        )
        if ($groupExists -eq 'true') {
            $appId = Invoke-AzCli -Arguments @(
                'resource', 'list', '--subscription', $SubscriptionId, '--resource-group', $groupName,
                '--resource-type', 'Microsoft.Web/sites', '--name', $appName, '--query', '[0].id', '--output', 'tsv'
            )
            if ($appId) {
                $currentImage = Invoke-AzCli -Arguments @(
                    'webapp', 'config', 'show', '--ids', $appId, '--query', 'linuxFxVersion', '--output', 'tsv'
                )
                if ($currentImage -match '^DOCKER\|[^/]+/commerce-api:([A-Za-z0-9_][A-Za-z0-9_.-]{0,127})$') {
                    $ContainerImageTag = $Matches[1]
                } elseif ($currentImage -like 'DOCKER|*') {
                    throw 'Supply ContainerImageTag explicitly before replacing the existing custom container.'
                }
            }
        }
    }

    $parameters = @(
        "location=$Location",
        "keyVaultName=$KeyVaultName",
        "keyVaultResourceGroup=$KeyVaultResourceGroup",
        "rabbitMqHost=$RabbitMqHost",
        "rabbitMqPort=$RabbitMqPort",
        "rabbitMqVirtualHost=$RabbitMqVirtualHost"
    )
    if ($ContainerImageTag) {
        $parameters += "containerImageTag=$ContainerImageTag"
    }
    $defaultName = "commerce-order-api-$Environment"
}

if (-not (Test-Path -LiteralPath $parametersFile -PathType Leaf)) {
    throw "Parameters file not found: $parametersFile"
}

$name = if ($DeploymentName) { $DeploymentName } else { $defaultName }
$arguments = @('deployment', $scope[0], $verb) + @($scope | Select-Object -Skip 1) + @(
    '--name', $name,
    '--location', $Location,
    '--template-file', $templateFile,
    '--parameters', "@$parametersFile"
) + $parameters
Invoke-AzCli -Arguments $arguments
