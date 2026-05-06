[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [string]$Region = 'us-east-1',

    [Parameter(Mandatory = $false)]
    [string]$ImageTag = (Get-Date -Format 'yyyyMMdd-HHmmss'),

    [Parameter(Mandatory = $false)]
    [string]$ClusterName = 'microservices-cluster',

    [Parameter(Mandatory = $false)]
    [string]$EcrRegistry,

    [Parameter(Mandatory = $false)]
    [switch]$SkipBuild,

    [Parameter(Mandatory = $false)]
    [switch]$SkipPush,

    [Parameter(Mandatory = $false)]
    [switch]$SkipDeploy
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Test-Tool {
    param([Parameter(Mandatory = $true)][string]$Name)
    if (-not (Get-Command $Name -ErrorAction SilentlyContinue)) {
        throw "Missing required tool: $Name"
    }
}

function Invoke-AwsRaw {
    param([Parameter(Mandatory = $true)][string[]]$Args)
    $output = & aws @Args 2>&1
    if ($LASTEXITCODE -ne 0) {
        $text = ($output | Out-String).Trim()
        throw "aws $($Args -join ' ') failed: $text"
    }
    return ($output | Out-String).Trim()
}

function Ensure-EcrRepository {
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryName,
        [Parameter(Mandatory = $true)][string]$AwsRegion
    )
    $repo = & aws ecr describe-repositories --repository-names $RepositoryName --region $AwsRegion 2>&1
    if ($LASTEXITCODE -ne 0) {
        Write-Host "Creating ECR repository '$RepositoryName' ..."
        & aws ecr create-repository --repository-name $RepositoryName --region $AwsRegion | Out-Null
    }
}

# Validate tools
Test-Tool -Name 'aws'
Test-Tool -Name 'docker'
if (-not $SkipDeploy) {
    Test-Tool -Name 'kubectl'
}

$workspaceRoot = (Resolve-Path (Join-Path $PSScriptRoot '..' '..')).Path
$servicePath = Join-Path $workspaceRoot 'manager' 'alertService'
$serviceName = 'alert-service'

if (-not (Test-Path $servicePath)) {
    throw "Service directory not found: $servicePath"
}

$dockerfile = Join-Path $servicePath 'Dockerfile'
if (-not (Test-Path $dockerfile)) {
    throw "Dockerfile missing: $dockerfile"
}

# Resolve AWS account + registry
$awsAccountId = (Invoke-AwsRaw -Args @('sts', 'get-caller-identity', '--query', 'Account', '--output', 'text')).Trim()
if ([string]::IsNullOrWhiteSpace($awsAccountId)) {
    throw 'Unable to resolve AWS account ID.'
}

if ([string]::IsNullOrWhiteSpace($EcrRegistry)) {
    $EcrRegistry = "$awsAccountId.dkr.ecr.$Region.amazonaws.com"
}

Write-Host "Region: $Region"
Write-Host "Cluster: $ClusterName"
Write-Host "ImageTag: $ImageTag"
Write-Host "ECR Registry: $EcrRegistry"
Write-Host "Service: $serviceName"
Write-Host "Path: $servicePath"

# Build
if (-not $SkipBuild) {
    Write-Host "Building Docker image for $serviceName ..."
    Push-Location $servicePath
    try {
        & docker build -t "$($serviceName):$ImageTag" -f $dockerfile .
        if ($LASTEXITCODE -ne 0) {
            throw "docker build failed for $serviceName"
        }
    }
    finally {
        Pop-Location
    }
}

# Push
if (-not $SkipPush) {
    Write-Host "Logging in to ECR ..."
    $password = Invoke-AwsRaw -Args @('ecr', 'get-login-password', '--region', $Region)
    $password | & docker login --username AWS --password-stdin $EcrRegistry | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw 'docker login to ECR failed'
    }

    Ensure-EcrRepository -RepositoryName $serviceName -AwsRegion $Region

    $remoteImage = "$EcrRegistry/$($serviceName):$ImageTag"
    Write-Host "Tagging and pushing $remoteImage ..."

    & docker tag "$($serviceName):$ImageTag" $remoteImage
    if ($LASTEXITCODE -ne 0) {
        throw "docker tag failed for $serviceName"
    }

    & docker push $remoteImage
    if ($LASTEXITCODE -ne 0) {
        throw "docker push failed for $serviceName"
    }
}

# Deploy
if (-not $SkipDeploy) {
    Write-Host "Updating kubeconfig for cluster $ClusterName ..."
    & aws eks update-kubeconfig --name $ClusterName --region $Region | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw 'aws eks update-kubeconfig failed'
    }

    $remoteImage = "$EcrRegistry/$($serviceName):$ImageTag"
    Write-Host "Updating deployment image to $remoteImage ..."
    & kubectl set image deployment/$serviceName app=$remoteImage -n manager
    if ($LASTEXITCODE -ne 0) {
        throw "kubectl set image failed for $serviceName"
    }

    Write-Host "Waiting for rollout ..."
    & kubectl rollout status deployment/$serviceName -n manager --timeout=120s
    if ($LASTEXITCODE -ne 0) {
        throw "rollout status check failed for $serviceName"
    }
}

Write-Host ''
Write-Host "Alert service deployed successfully." -ForegroundColor Green
Write-Host "Image: $EcrRegistry/$($serviceName):$ImageTag"
