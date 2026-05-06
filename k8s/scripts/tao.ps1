[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [string]$ClusterName = 'microservices-cluster',

    [Parameter(Mandatory = $false)]
    [string]$Region = 'us-east-1',

    [Parameter(Mandatory = $false)]
    [string]$K8sVersion = '1.33',

    [Parameter(Mandatory = $false)]
    [string]$SystemNodegroupName = 'standard-workers',

    [Parameter(Mandatory = $false)]
    [string]$SystemNodeType = 't3.micro',

    [Parameter(Mandatory = $false)]
    [int]$SystemNodeDesired = 4,

    [Parameter(Mandatory = $false)]
    [int]$SystemNodeMin = 4,

    [Parameter(Mandatory = $false)]
    [int]$SystemNodeMax = 4,

    [Parameter(Mandatory = $false)]
    [string]$WorkloadNodegroupName = 'workload-large',

    [Parameter(Mandatory = $false)]
    [string]$WorkloadNodeType = 'm7i.large',

    [Parameter(Mandatory = $false)]
    [int]$WorkloadNodeDesired = 2,

    [Parameter(Mandatory = $false)]
    [int]$WorkloadNodeMin = 2,

    [Parameter(Mandatory = $false)]
    [int]$WorkloadNodeMax = 2,

    [Parameter(Mandatory = $false)]
    [string]$ImageTag = 'latest',

    [Parameter(Mandatory = $false)]
    [string]$EcrRegistry,

    [Parameter(Mandatory = $false)]
    [string]$AcmCertArn = '',

    [Parameter(Mandatory = $false)]
    [string]$GrafanaAdminPassword = 'change-me',

    [Parameter(Mandatory = $false)]
    [switch]$SkipBuild,

    [Parameter(Mandatory = $false)]
    [switch]$SkipPush,

    [Parameter(Mandatory = $false)]
    [switch]$SkipDeploy,

    [Parameter(Mandatory = $false)]
    [switch]$SkipMonitoring,

    [Parameter(Mandatory = $false)]
    [switch]$SkipServiceAccounts,

    [Parameter(Mandatory = $false)]
    [switch]$ApplyTemplateSecrets,

    [Parameter(Mandatory = $false)]
    [switch]$DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false

function Test-Tool {
    param([Parameter(Mandatory = $true)][string]$Name)

    if (-not (Get-Command $Name -ErrorAction SilentlyContinue)) {
        throw "Missing required tool: $Name"
    }
}

function To-Array {
    param($Value)

    $items = @()
    if ($null -ne $Value) {
        $items = @($Value)
    }

    Write-Output -NoEnumerate $items
}

function Invoke-AwsRaw {
    param(
        [Parameter(Mandatory = $true)][string[]]$Args,
        [Parameter(Mandatory = $false)][switch]$IgnoreError
    )

    $stdoutFile = [System.IO.Path]::GetTempFileName()
    $stderrFile = [System.IO.Path]::GetTempFileName()
    try {
        $proc = Start-Process -FilePath 'aws' -ArgumentList $Args -NoNewWindow -Wait -PassThru -RedirectStandardOutput $stdoutFile -RedirectStandardError $stderrFile
        $exitCode = $proc.ExitCode
        $stdout = Get-Content -Path $stdoutFile -Raw
        $stderr = Get-Content -Path $stderrFile -Raw
        $text = @($stdout, $stderr) -join "`n"
        $output = ($text.Trim())
    }
    finally {
        if (Test-Path $stdoutFile) {
            Remove-Item $stdoutFile -Force
        }
        if (Test-Path $stderrFile) {
            Remove-Item $stderrFile -Force
        }
    }

    if ($exitCode -ne 0) {
        if ($IgnoreError) {
            return $null
        }

        $text = ($output | Out-String).Trim()
        if ([string]::IsNullOrWhiteSpace($text)) {
            $text = 'Unknown AWS CLI error.'
        }

        throw "aws $($Args -join ' ') failed: $text"
    }

    return ($output | Out-String).Trim()
}

function Invoke-AwsJson {
    param(
        [Parameter(Mandatory = $true)][string[]]$Args,
        [Parameter(Mandatory = $false)][switch]$IgnoreError
    )

    $text = Invoke-AwsRaw -Args ($Args + @('--output', 'json')) -IgnoreError:$IgnoreError
    if ([string]::IsNullOrWhiteSpace($text)) {
        return $null
    }

    return $text | ConvertFrom-Json
}

function Invoke-Checked {
    param(
        [Parameter(Mandatory = $true)][string]$Description,
        [Parameter(Mandatory = $true)][scriptblock]$Action
    )

    & $Action
    if ($LASTEXITCODE -ne 0) {
        throw "$Description failed (exit code $LASTEXITCODE)."
    }
}

function Test-EksClusterExists {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][string]$AwsRegion
    )

    $cluster = Invoke-AwsRaw -Args @('eks', 'describe-cluster', '--name', $Name, '--region', $AwsRegion) -IgnoreError
    return -not [string]::IsNullOrWhiteSpace($cluster)
}

function Ensure-EksCluster {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][string]$AwsRegion,
        [Parameter(Mandatory = $true)][string]$Version,
        [Parameter(Mandatory = $true)][string]$NodegroupName,
        [Parameter(Mandatory = $true)][string]$NodeType,
        [Parameter(Mandatory = $true)][int]$Desired,
        [Parameter(Mandatory = $true)][int]$Min,
        [Parameter(Mandatory = $true)][int]$Max
    )

    if (Test-EksClusterExists -Name $Name -AwsRegion $AwsRegion) {
        Write-Host "EKS cluster '$Name' already exists in $AwsRegion."
        return
    }

    Write-Host "Creating EKS cluster '$Name' in $AwsRegion (k8s=$Version) ..."
    Invoke-Checked -Description 'eksctl create cluster' -Action {
        & eksctl create cluster `
            --name $Name `
            --region $AwsRegion `
            --version $Version `
            --managed `
            --nodegroup-name $NodegroupName `
            --node-type $NodeType `
            --nodes $Desired `
            --nodes-min $Min `
            --nodes-max $Max
    }
}

function Ensure-ManagedNodegroup {
    param(
        [Parameter(Mandatory = $true)][string]$ClusterName,
        [Parameter(Mandatory = $true)][string]$Region,
        [Parameter(Mandatory = $true)][string]$NodegroupName,
        [Parameter(Mandatory = $true)][string]$NodeType,
        [Parameter(Mandatory = $true)][int]$Desired,
        [Parameter(Mandatory = $true)][int]$Min,
        [Parameter(Mandatory = $true)][int]$Max
    )

    $existing = Invoke-AwsRaw -Args @('eks', 'describe-nodegroup', '--cluster-name', $ClusterName, '--nodegroup-name', $NodegroupName, '--region', $Region) -IgnoreError

    if ([string]::IsNullOrWhiteSpace($existing)) {
        Write-Host "Creating nodegroup '$NodegroupName' (type=$NodeType desired=$Desired) ..."
        Invoke-Checked -Description "eksctl create nodegroup $NodegroupName" -Action {
            & eksctl create nodegroup `
                --cluster $ClusterName `
                --region $Region `
                --name $NodegroupName `
                --node-type $NodeType `
                --nodes $Desired `
                --nodes-min $Min `
                --nodes-max $Max `
                --managed
        }
    }
    else {
        Write-Host "Nodegroup '$NodegroupName' exists. Updating scaling to min=$Min max=$Max desired=$Desired ..."
        Invoke-Checked -Description "aws eks update-nodegroup-config $NodegroupName" -Action {
            & aws eks update-nodegroup-config `
                --cluster-name $ClusterName `
                --nodegroup-name $NodegroupName `
                --region $Region `
                --scaling-config "minSize=$Min,maxSize=$Max,desiredSize=$Desired" | Out-Null
        }
    }

    Write-Host "Waiting for nodegroup '$NodegroupName' to become ACTIVE ..."
    Invoke-Checked -Description "aws eks wait nodegroup-active $NodegroupName" -Action {
        & aws eks wait nodegroup-active --cluster-name $ClusterName --nodegroup-name $NodegroupName --region $Region
    }
}

function Update-Kubeconfig {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][string]$AwsRegion
    )

    Invoke-Checked -Description 'aws eks update-kubeconfig' -Action {
        & aws eks update-kubeconfig --name $Name --region $AwsRegion | Out-Null
    }
}

function Ensure-EcrRepository {
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryName,
        [Parameter(Mandatory = $true)][string]$AwsRegion
    )

    $repo = Invoke-AwsRaw -Args @('ecr', 'describe-repositories', '--repository-names', $RepositoryName, '--region', $AwsRegion) -IgnoreError
    if ([string]::IsNullOrWhiteSpace($repo)) {
        Write-Host "Creating ECR repository '$RepositoryName' ..."
        Invoke-AwsRaw -Args @('ecr', 'create-repository', '--repository-name', $RepositoryName, '--region', $AwsRegion) | Out-Null
    }
}

function Login-Ecr {
    param(
        [Parameter(Mandatory = $true)][string]$Registry,
        [Parameter(Mandatory = $true)][string]$AwsRegion
    )

    $password = Invoke-AwsRaw -Args @('ecr', 'get-login-password', '--region', $AwsRegion)
    if ([string]::IsNullOrWhiteSpace($password)) {
        throw 'Could not get ECR login password.'
    }

    $password | docker login --username AWS --password-stdin $Registry | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw 'docker login to ECR failed.'
    }
}

function Build-And-PushImages {
    param(
        [Parameter(Mandatory = $true)][string]$WorkspaceRoot,
        [Parameter(Mandatory = $true)][string]$Registry,
        [Parameter(Mandatory = $true)][string]$Tag,
        [Parameter(Mandatory = $true)][string]$AwsRegion,
        [Parameter(Mandatory = $true)][bool]$DoBuild,
        [Parameter(Mandatory = $true)][bool]$DoPush
    )

    $services = @(
        [pscustomobject]@{ Name = 'agent1-inventory-service'; Path = (Join-Path $WorkspaceRoot 'agent1\inventoryService') },
        [pscustomobject]@{ Name = 'agent1-order-service'; Path = (Join-Path $WorkspaceRoot 'agent1\orderService') },
        [pscustomobject]@{ Name = 'agent1-product-service'; Path = (Join-Path $WorkspaceRoot 'agent1\productService') },
        [pscustomobject]@{ Name = 'agent1-revenue-service'; Path = (Join-Path $WorkspaceRoot 'agent1\revenueService') },
        [pscustomobject]@{ Name = 'agent2-inventory-service'; Path = (Join-Path $WorkspaceRoot 'agent2\inventoryService') },
        [pscustomobject]@{ Name = 'agent2-order-service'; Path = (Join-Path $WorkspaceRoot 'agent2\orderService') },
        [pscustomobject]@{ Name = 'agent2-product-service'; Path = (Join-Path $WorkspaceRoot 'agent2\productService') },
        [pscustomobject]@{ Name = 'agent2-revenue-service'; Path = (Join-Path $WorkspaceRoot 'agent2\revenueService') },
        [pscustomobject]@{ Name = 'alert-service'; Path = (Join-Path $WorkspaceRoot 'manager\alertService') },
        [pscustomobject]@{ Name = 'automation-action-service'; Path = (Join-Path $WorkspaceRoot 'manager\automationActionService') },
        [pscustomobject]@{ Name = 'central-analytics-service'; Path = (Join-Path $WorkspaceRoot 'manager\centralAnalyticsService') },
        [pscustomobject]@{ Name = 'central-api-gateway'; Path = (Join-Path $WorkspaceRoot 'manager\centralAPIGateway') },
        [pscustomobject]@{ Name = 'data-aggregation-service'; Path = (Join-Path $WorkspaceRoot 'manager\dataAggregationService') },
        [pscustomobject]@{ Name = 'master-data-service'; Path = (Join-Path $WorkspaceRoot 'manager\masterDataService') },
        [pscustomobject]@{ Name = 'report-service'; Path = (Join-Path $WorkspaceRoot 'manager\reportService') }
    )

    foreach ($service in $services) {
        if (-not (Test-Path $service.Path)) {
            throw "Service directory not found: $($service.Path)"
        }

        $dockerfile = Join-Path $service.Path 'Dockerfile'
        if (-not (Test-Path $dockerfile)) {
            throw "Dockerfile missing: $dockerfile"
        }

        Write-Host "Processing image '$($service.Name)' ..."
        Push-Location $service.Path
        try {
            if ($DoBuild) {
                if (-not (Test-Path '.\mvnw.cmd')) {
                    throw "mvnw.cmd not found in $($service.Path)"
                }

                Invoke-Checked -Description "Maven package $($service.Name)" -Action {
                    & .\mvnw.cmd -DskipTests package
                }

                Invoke-Checked -Description "docker build $($service.Name)" -Action {
                    & docker build -t "$($service.Name):$Tag" -f .\Dockerfile .
                }
            }

            if ($DoPush) {
                Ensure-EcrRepository -RepositoryName $service.Name -AwsRegion $AwsRegion

                $remoteImage = "$Registry/$($service.Name):$Tag"
                Invoke-Checked -Description "docker tag $($service.Name)" -Action {
                    & docker tag "$($service.Name):$Tag" $remoteImage
                }

                Invoke-Checked -Description "docker push $($service.Name)" -Action {
                    & docker push $remoteImage
                }
            }
        }
        finally {
            Pop-Location
        }
    }
}

function Get-RenderedContent {
    param(
        [Parameter(Mandatory = $true)][string]$Content,
        [Parameter(Mandatory = $true)][hashtable]$Tokens
    )

    $rendered = $Content
    foreach ($token in $Tokens.Keys) {
        $rendered = $rendered.Replace($token, $Tokens[$token])
    }

    return $rendered
}

function Test-UnresolvedTokens {
    param([Parameter(Mandatory = $true)][string]$Content)

    return [regex]::Matches($Content, '<[A-Z0-9_]+>')
}

function Apply-Manifests {
    param(
        [Parameter(Mandatory = $true)][string]$WorkspaceRoot,
        [Parameter(Mandatory = $true)][hashtable]$Tokens,
        [Parameter(Mandatory = $true)][bool]$IncludeMonitoring,
        [Parameter(Mandatory = $true)][bool]$IncludeServiceAccounts,
        [Parameter(Mandatory = $true)][bool]$ApplySecrets,
        [Parameter(Mandatory = $true)][bool]$UseDryRun
    )

    $k8sRoot = Join-Path $WorkspaceRoot 'k8s'

    $priorityFiles = @(
        (Join-Path $k8sRoot 'namespaces\namespaces.yaml'),
        (Join-Path $k8sRoot 'aws\storageclass.yaml')
    )

    if ($IncludeServiceAccounts) {
        $priorityFiles += Join-Path $k8sRoot 'aws\service-accounts.yaml'
    }

    $manifestRoots = @(
        (Join-Path $k8sRoot 'agent1'),
        (Join-Path $k8sRoot 'agent2'),
        (Join-Path $k8sRoot 'manager')
    )

    if ($IncludeMonitoring) {
        $manifestRoots += Join-Path $k8sRoot 'monitoring'
    }

    $manifestFiles = New-Object System.Collections.Generic.List[object]

    foreach ($file in $priorityFiles) {
        if (Test-Path $file) {
            $manifestFiles.Add((Get-Item $file))
        }
    }

    foreach ($root in $manifestRoots) {
        if (-not (Test-Path $root)) {
            Write-Warning "Manifest directory missing: $root"
            continue
        }

        $files = Get-ChildItem -Path $root -Recurse -File -Filter '*.yaml' | Sort-Object FullName
        foreach ($file in $files) {
            $manifestFiles.Add($file)
        }
    }

    foreach ($manifest in $manifestFiles) {
        if (($manifest.Name -ieq 'secret.yaml') -and (-not $ApplySecrets)) {
            Write-Host "Skipping template secret file: $($manifest.FullName)"
            continue
        }

        $raw = Get-Content -Path $manifest.FullName -Raw
        $rendered = Get-RenderedContent -Content $raw -Tokens $Tokens

        $unresolved = Test-UnresolvedTokens -Content $rendered
        if (@($unresolved).Count -gt 0) {
            $uniqueTokens = @($unresolved | ForEach-Object { $_.Value } | Select-Object -Unique)
            throw "Unresolved placeholder(s) in $($manifest.FullName): $($uniqueTokens -join ', ')"
        }

        $tempFile = [System.IO.Path]::GetTempFileName()
        try {
            Set-Content -Path $tempFile -Value $rendered -Encoding ascii
            if ($UseDryRun) {
                & kubectl apply --dry-run=client --validate=false -f $tempFile | Out-Null
            }
            else {
                & kubectl apply -f $tempFile | Out-Null
            }

            if ($LASTEXITCODE -ne 0) {
                throw "kubectl apply failed for manifest $($manifest.FullName)"
            }
        }
        finally {
            if (Test-Path $tempFile) {
                Remove-Item $tempFile -Force
            }
        }
    }
}

Test-Tool -Name 'aws'
Test-Tool -Name 'kubectl'
Test-Tool -Name 'eksctl'

if (-not $SkipBuild -or -not $SkipPush) {
    Test-Tool -Name 'docker'
}

$workspaceRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$awsAccountId = (Invoke-AwsRaw -Args @('sts', 'get-caller-identity', '--query', 'Account', '--output', 'text')).Trim()
if ([string]::IsNullOrWhiteSpace($awsAccountId)) {
    throw 'Unable to resolve AWS account ID.'
}

if ([string]::IsNullOrWhiteSpace($EcrRegistry)) {
    $EcrRegistry = "$awsAccountId.dkr.ecr.$Region.amazonaws.com"
}

Write-Host "ClusterName: $ClusterName"
Write-Host "Region: $Region"
Write-Host "K8sVersion: $K8sVersion"
Write-Host "System nodes: $SystemNodeDesired x $SystemNodeType"
Write-Host "Workload nodes: $WorkloadNodeDesired x $WorkloadNodeType"
Write-Host "ImageTag: $ImageTag"
Write-Host "EcrRegistry: $EcrRegistry"

Ensure-EksCluster `
    -Name $ClusterName `
    -AwsRegion $Region `
    -Version $K8sVersion `
    -NodegroupName $SystemNodegroupName `
    -NodeType $SystemNodeType `
    -Desired $SystemNodeDesired `
    -Min $SystemNodeMin `
    -Max $SystemNodeMax

Update-Kubeconfig -Name $ClusterName -AwsRegion $Region

Invoke-Checked -Description 'Associate OIDC provider' -Action {
    & eksctl utils associate-iam-oidc-provider --cluster $ClusterName --region $Region --approve
}

Ensure-ManagedNodegroup `
    -ClusterName $ClusterName `
    -Region $Region `
    -NodegroupName $SystemNodegroupName `
    -NodeType $SystemNodeType `
    -Desired $SystemNodeDesired `
    -Min $SystemNodeMin `
    -Max $SystemNodeMax

Ensure-ManagedNodegroup `
    -ClusterName $ClusterName `
    -Region $Region `
    -NodegroupName $WorkloadNodegroupName `
    -NodeType $WorkloadNodeType `
    -Desired $WorkloadNodeDesired `
    -Min $WorkloadNodeMin `
    -Max $WorkloadNodeMax

if (-not $SkipPush) {
    Login-Ecr -Registry $EcrRegistry -AwsRegion $Region
}

if (-not $SkipBuild -or -not $SkipPush) {
    Build-And-PushImages `
        -WorkspaceRoot $workspaceRoot `
        -Registry $EcrRegistry `
        -Tag $ImageTag `
        -AwsRegion $Region `
        -DoBuild (-not $SkipBuild) `
        -DoPush (-not $SkipPush)
}

if (-not $SkipDeploy) {
    $tokens = @{
        '<ECR_REGISTRY>' = $EcrRegistry
        '<IMAGE_TAG>' = $ImageTag
        '<ACM_CERT_ARN>' = $AcmCertArn
        '<GRAFANA_ADMIN_PASSWORD>' = $GrafanaAdminPassword
        '<AWS_ACCOUNT_ID>' = $awsAccountId
        '<EKS_CLUSTER_NAME>' = $ClusterName
    }

    Apply-Manifests `
        -WorkspaceRoot $workspaceRoot `
        -Tokens $tokens `
        -IncludeMonitoring (-not $SkipMonitoring) `
        -IncludeServiceAccounts (-not $SkipServiceAccounts) `
        -ApplySecrets $ApplyTemplateSecrets.IsPresent `
        -UseDryRun $DryRun.IsPresent
}

Write-Host ''
Write-Host 'Create flow completed.' -ForegroundColor Green
Write-Host "Cluster: $ClusterName ($Region)"
Write-Host "Nodegroups: $SystemNodeDesired x $SystemNodeType and $WorkloadNodeDesired x $WorkloadNodeType"
