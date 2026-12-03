[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet('dev', 'prod')]
    [string]$Environment,
    [Parameter(Mandatory)]
    [string]$SubscriptionId,
    [Parameter(Mandatory)]
    [string]$KeyVaultName,
    [Parameter(Mandatory)]
    [string]$KeyVaultResourceGroup,
    [Parameter(Mandatory)]
    [string]$RabbitMqHost,
    [ValidateRange(1, 65535)]
    [int]$RabbitMqPort = 5671,
    [string]$RabbitMqVirtualHost = '/',
    [string]$Location = 'westeurope',
    [string]$ContainerImageTag,
    [switch]$DeployPlatform,
    [string]$PlatformParametersFile,
    [switch]$SkipWhatIf
)

$ErrorActionPreference = 'Stop'
$scriptPath = Join-Path $PSScriptRoot 'bootstrap.ps1'

if ($DeployPlatform) {
    $platform = @{
        Target = 'platform'
        Location = $Location
        PlatformParametersFile = $PlatformParametersFile
    }
    if (-not $SkipWhatIf) {
        & $scriptPath @platform -Action validate
        & $scriptPath @platform -Action what-if
    }
    & $scriptPath @platform -Action deploy
}

$workload = @{
    Target = 'order-api'
    Environment = $Environment
    SubscriptionId = $SubscriptionId
    Location = $Location
    KeyVaultName = $KeyVaultName
    KeyVaultResourceGroup = $KeyVaultResourceGroup
    RabbitMqHost = $RabbitMqHost
    RabbitMqPort = $RabbitMqPort
    RabbitMqVirtualHost = $RabbitMqVirtualHost
    ContainerImageTag = $ContainerImageTag
}
if (-not $SkipWhatIf) {
    & $scriptPath @workload -Action validate
    & $scriptPath @workload -Action what-if
}
& $scriptPath @workload -Action deploy
