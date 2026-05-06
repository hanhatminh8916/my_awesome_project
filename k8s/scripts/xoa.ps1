[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [string]$Region = 'us-east-1',

    [Parameter(Mandatory = $false)]
    [switch]$AllRegions,

    [Parameter(Mandatory = $false)]
    [switch]$DeleteS3,

    [Parameter(Mandatory = $false)]
    [switch]$Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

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

    $output = & aws @Args 2>&1
    $exitCode = $LASTEXITCODE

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

function Invoke-BestEffort {
    param(
        [Parameter(Mandatory = $true)][scriptblock]$Action,
        [Parameter(Mandatory = $true)][string]$Description
    )

    try {
        & $Action | Out-Null
    }
    catch {
        Write-Warning "$Description failed: $($_.Exception.Message)"
    }
}

function Get-TargetRegions {
    param(
        [Parameter(Mandatory = $true)][string]$DefaultRegion,
        [Parameter(Mandatory = $true)][bool]$UseAllRegions
    )

    if (-not $UseAllRegions) {
        return @($DefaultRegion)
    }

    $regions = To-Array (Invoke-AwsJson -Args @('ec2', 'describe-regions', '--all-regions', '--query', 'Regions[].RegionName') -IgnoreError)
    if ($regions.Count -eq 0) {
        throw 'Unable to resolve AWS regions. Check permissions for ec2:DescribeRegions.'
    }

    return $regions
}

function Remove-EksResources {
    param([Parameter(Mandatory = $true)][string]$CurrentRegion)

    $clusters = To-Array (Invoke-AwsJson -Args @('eks', 'list-clusters', '--region', $CurrentRegion, '--query', 'clusters') -IgnoreError)
    foreach ($cluster in $clusters) {
        Write-Host "Deleting EKS cluster '$cluster' in $CurrentRegion ..."

        $fargateProfiles = To-Array (Invoke-AwsJson -Args @('eks', 'list-fargate-profiles', '--cluster-name', $cluster, '--region', $CurrentRegion, '--query', 'fargateProfileNames') -IgnoreError)
        foreach ($profile in $fargateProfiles) {
            Write-Host "  Deleting fargate profile '$profile' ..."
            Invoke-BestEffort -Description "Delete fargate profile $profile" -Action {
                Invoke-AwsRaw -Args @('eks', 'delete-fargate-profile', '--cluster-name', $cluster, '--fargate-profile-name', $profile, '--region', $CurrentRegion)
            }
            Invoke-BestEffort -Description "Wait fargate profile deleted $profile" -Action {
                Invoke-AwsRaw -Args @('eks', 'wait', 'fargate-profile-deleted', '--cluster-name', $cluster, '--fargate-profile-name', $profile, '--region', $CurrentRegion)
            }
        }

        $nodegroups = To-Array (Invoke-AwsJson -Args @('eks', 'list-nodegroups', '--cluster-name', $cluster, '--region', $CurrentRegion, '--query', 'nodegroups') -IgnoreError)
        foreach ($nodegroup in $nodegroups) {
            Write-Host "  Deleting nodegroup '$nodegroup' ..."
            Invoke-BestEffort -Description "Delete nodegroup $nodegroup" -Action {
                Invoke-AwsRaw -Args @('eks', 'delete-nodegroup', '--cluster-name', $cluster, '--nodegroup-name', $nodegroup, '--region', $CurrentRegion)
            }
            Invoke-BestEffort -Description "Wait nodegroup deleted $nodegroup" -Action {
                Invoke-AwsRaw -Args @('eks', 'wait', 'nodegroup-deleted', '--cluster-name', $cluster, '--nodegroup-name', $nodegroup, '--region', $CurrentRegion)
            }
        }

        Invoke-BestEffort -Description "Delete EKS cluster $cluster" -Action {
            Invoke-AwsRaw -Args @('eks', 'delete-cluster', '--name', $cluster, '--region', $CurrentRegion)
        }
        Invoke-BestEffort -Description "Wait EKS cluster deleted $cluster" -Action {
            Invoke-AwsRaw -Args @('eks', 'wait', 'cluster-deleted', '--name', $cluster, '--region', $CurrentRegion)
        }
    }
}

function Remove-EcsResources {
    param([Parameter(Mandatory = $true)][string]$CurrentRegion)

    $clusters = To-Array (Invoke-AwsJson -Args @('ecs', 'list-clusters', '--region', $CurrentRegion, '--query', 'clusterArns') -IgnoreError)
    foreach ($clusterArn in $clusters) {
        Write-Host "Deleting ECS cluster '$clusterArn' in $CurrentRegion ..."

        $services = To-Array (Invoke-AwsJson -Args @('ecs', 'list-services', '--cluster', $clusterArn, '--region', $CurrentRegion, '--query', 'serviceArns') -IgnoreError)
        foreach ($serviceArn in $services) {
            Invoke-BestEffort -Description "Scale ECS service to zero $serviceArn" -Action {
                Invoke-AwsRaw -Args @('ecs', 'update-service', '--cluster', $clusterArn, '--service', $serviceArn, '--desired-count', '0', '--region', $CurrentRegion)
            }
            Invoke-BestEffort -Description "Delete ECS service $serviceArn" -Action {
                Invoke-AwsRaw -Args @('ecs', 'delete-service', '--cluster', $clusterArn, '--service', $serviceArn, '--force', '--region', $CurrentRegion)
            }
        }

        $tasks = To-Array (Invoke-AwsJson -Args @('ecs', 'list-tasks', '--cluster', $clusterArn, '--region', $CurrentRegion, '--query', 'taskArns') -IgnoreError)
        foreach ($taskArn in $tasks) {
            Invoke-BestEffort -Description "Stop ECS task $taskArn" -Action {
                Invoke-AwsRaw -Args @('ecs', 'stop-task', '--cluster', $clusterArn, '--task', $taskArn, '--region', $CurrentRegion)
            }
        }

        Invoke-BestEffort -Description "Delete ECS cluster $clusterArn" -Action {
            Invoke-AwsRaw -Args @('ecs', 'delete-cluster', '--cluster', $clusterArn, '--region', $CurrentRegion)
        }
    }
}

function Remove-AutoScalingGroups {
    param([Parameter(Mandatory = $true)][string]$CurrentRegion)

    $groupNames = To-Array (Invoke-AwsJson -Args @('autoscaling', 'describe-auto-scaling-groups', '--region', $CurrentRegion, '--query', 'AutoScalingGroups[].AutoScalingGroupName') -IgnoreError)
    foreach ($groupName in $groupNames) {
        Write-Host "Deleting Auto Scaling group '$groupName' in $CurrentRegion ..."
        Invoke-BestEffort -Description "Scale Auto Scaling group $groupName to zero" -Action {
            Invoke-AwsRaw -Args @('autoscaling', 'update-auto-scaling-group', '--auto-scaling-group-name', $groupName, '--min-size', '0', '--max-size', '0', '--desired-capacity', '0', '--region', $CurrentRegion)
        }
        Invoke-BestEffort -Description "Delete Auto Scaling group $groupName" -Action {
            Invoke-AwsRaw -Args @('autoscaling', 'delete-auto-scaling-group', '--auto-scaling-group-name', $groupName, '--force-delete', '--region', $CurrentRegion)
        }
    }
}

function Remove-Ec2Instances {
    param([Parameter(Mandatory = $true)][string]$CurrentRegion)

    $instanceIds = To-Array (Invoke-AwsJson -Args @('ec2', 'describe-instances', '--region', $CurrentRegion, '--filters', 'Name=instance-state-name,Values=pending,running,stopping,stopped', '--query', 'Reservations[].Instances[].InstanceId') -IgnoreError)
    if ($instanceIds.Count -eq 0) {
        return
    }

    Write-Host "Terminating EC2 instances in $CurrentRegion ..."
    Invoke-BestEffort -Description 'Terminate EC2 instances' -Action {
        Invoke-AwsRaw -Args (@('ec2', 'terminate-instances', '--region', $CurrentRegion, '--instance-ids') + $instanceIds)
    }
    Invoke-BestEffort -Description 'Wait EC2 instance termination' -Action {
        Invoke-AwsRaw -Args (@('ec2', 'wait', 'instance-terminated', '--region', $CurrentRegion, '--instance-ids') + $instanceIds)
    }
}

function Remove-LoadBalancers {
    param([Parameter(Mandatory = $true)][string]$CurrentRegion)

    $lbArnsV2 = To-Array (Invoke-AwsJson -Args @('elbv2', 'describe-load-balancers', '--region', $CurrentRegion, '--query', 'LoadBalancers[].LoadBalancerArn') -IgnoreError)
    foreach ($lbArn in $lbArnsV2) {
        Write-Host "Deleting ELBv2 '$lbArn' in $CurrentRegion ..."
        Invoke-BestEffort -Description "Delete ELBv2 $lbArn" -Action {
            Invoke-AwsRaw -Args @('elbv2', 'delete-load-balancer', '--load-balancer-arn', $lbArn, '--region', $CurrentRegion)
        }
    }

    $classicLbs = To-Array (Invoke-AwsJson -Args @('elb', 'describe-load-balancers', '--region', $CurrentRegion, '--query', 'LoadBalancerDescriptions[].LoadBalancerName') -IgnoreError)
    foreach ($lbName in $classicLbs) {
        Write-Host "Deleting classic ELB '$lbName' in $CurrentRegion ..."
        Invoke-BestEffort -Description "Delete classic ELB $lbName" -Action {
            Invoke-AwsRaw -Args @('elb', 'delete-load-balancer', '--load-balancer-name', $lbName, '--region', $CurrentRegion)
        }
    }
}

function Remove-NatGateways {
    param([Parameter(Mandatory = $true)][string]$CurrentRegion)

    $natGatewayIds = To-Array (Invoke-AwsJson -Args @('ec2', 'describe-nat-gateways', '--region', $CurrentRegion, '--filter', 'Name=state,Values=available,pending,failed', '--query', 'NatGateways[].NatGatewayId') -IgnoreError)
    foreach ($natGatewayId in $natGatewayIds) {
        Write-Host "Deleting NAT gateway '$natGatewayId' in $CurrentRegion ..."
        Invoke-BestEffort -Description "Delete NAT gateway $natGatewayId" -Action {
            Invoke-AwsRaw -Args @('ec2', 'delete-nat-gateway', '--nat-gateway-id', $natGatewayId, '--region', $CurrentRegion)
        }
    }
}

function Remove-ElasticIps {
    param([Parameter(Mandatory = $true)][string]$CurrentRegion)

    $addresses = To-Array (Invoke-AwsJson -Args @('ec2', 'describe-addresses', '--region', $CurrentRegion, '--query', 'Addresses[].{AllocationId:AllocationId,AssociationId:AssociationId,PublicIp:PublicIp}') -IgnoreError)
    foreach ($address in $addresses) {
        $allocationId = [string]$address.AllocationId
        $associationId = [string]$address.AssociationId
        $publicIp = [string]$address.PublicIp

        if (-not [string]::IsNullOrWhiteSpace($associationId)) {
            Invoke-BestEffort -Description "Disassociate EIP $publicIp" -Action {
                Invoke-AwsRaw -Args @('ec2', 'disassociate-address', '--association-id', $associationId, '--region', $CurrentRegion)
            }
        }

        if (-not [string]::IsNullOrWhiteSpace($allocationId)) {
            Invoke-BestEffort -Description "Release EIP allocation $allocationId" -Action {
                Invoke-AwsRaw -Args @('ec2', 'release-address', '--allocation-id', $allocationId, '--region', $CurrentRegion)
            }
        }
        elseif (-not [string]::IsNullOrWhiteSpace($publicIp)) {
            Invoke-BestEffort -Description "Release EIP $publicIp" -Action {
                Invoke-AwsRaw -Args @('ec2', 'release-address', '--public-ip', $publicIp, '--region', $CurrentRegion)
            }
        }
    }
}

function Remove-EbsVolumes {
    param([Parameter(Mandatory = $true)][string]$CurrentRegion)

    $volumes = To-Array (Invoke-AwsJson -Args @('ec2', 'describe-volumes', '--region', $CurrentRegion, '--filters', 'Name=status,Values=available', '--query', 'Volumes[].VolumeId') -IgnoreError)
    foreach ($volumeId in $volumes) {
        Write-Host "Deleting EBS volume '$volumeId' in $CurrentRegion ..."
        Invoke-BestEffort -Description "Delete EBS volume $volumeId" -Action {
            Invoke-AwsRaw -Args @('ec2', 'delete-volume', '--volume-id', $volumeId, '--region', $CurrentRegion)
        }
    }
}

function Remove-RdsResources {
    param([Parameter(Mandatory = $true)][string]$CurrentRegion)

    $dbInstances = To-Array (Invoke-AwsJson -Args @('rds', 'describe-db-instances', '--region', $CurrentRegion, '--query', 'DBInstances[].DBInstanceIdentifier') -IgnoreError)
    foreach ($dbInstance in $dbInstances) {
        Write-Host "Deleting RDS instance '$dbInstance' in $CurrentRegion ..."
        Invoke-BestEffort -Description "Delete RDS instance $dbInstance" -Action {
            Invoke-AwsRaw -Args @('rds', 'delete-db-instance', '--db-instance-identifier', $dbInstance, '--skip-final-snapshot', '--delete-automated-backups', '--region', $CurrentRegion)
        }
    }

    $dbClusters = To-Array (Invoke-AwsJson -Args @('rds', 'describe-db-clusters', '--region', $CurrentRegion, '--query', 'DBClusters[].DBClusterIdentifier') -IgnoreError)
    foreach ($dbCluster in $dbClusters) {
        Write-Host "Deleting RDS cluster '$dbCluster' in $CurrentRegion ..."
        Invoke-BestEffort -Description "Delete RDS cluster $dbCluster" -Action {
            Invoke-AwsRaw -Args @('rds', 'delete-db-cluster', '--db-cluster-identifier', $dbCluster, '--skip-final-snapshot', '--region', $CurrentRegion)
        }
    }
}

function Remove-ElastiCacheResources {
    param([Parameter(Mandatory = $true)][string]$CurrentRegion)

    $replicationGroups = To-Array (Invoke-AwsJson -Args @('elasticache', 'describe-replication-groups', '--region', $CurrentRegion, '--query', 'ReplicationGroups[].ReplicationGroupId') -IgnoreError)
    foreach ($groupId in $replicationGroups) {
        Write-Host "Deleting ElastiCache replication group '$groupId' in $CurrentRegion ..."
        Invoke-BestEffort -Description "Delete ElastiCache replication group $groupId" -Action {
            Invoke-AwsRaw -Args @('elasticache', 'delete-replication-group', '--replication-group-id', $groupId, '--retain-primary-cluster', 'false', '--region', $CurrentRegion)
        }
    }

    $cacheClusters = To-Array (Invoke-AwsJson -Args @('elasticache', 'describe-cache-clusters', '--region', $CurrentRegion, '--show-cache-node-info', '--query', 'CacheClusters[?ReplicationGroupId==null].CacheClusterId') -IgnoreError)
    foreach ($clusterId in $cacheClusters) {
        Write-Host "Deleting ElastiCache cluster '$clusterId' in $CurrentRegion ..."
        Invoke-BestEffort -Description "Delete ElastiCache cluster $clusterId" -Action {
            Invoke-AwsRaw -Args @('elasticache', 'delete-cache-cluster', '--cache-cluster-id', $clusterId, '--region', $CurrentRegion)
        }
    }
}

function Remove-OpenSearchResources {
    param([Parameter(Mandatory = $true)][string]$CurrentRegion)

    $domains = To-Array (Invoke-AwsJson -Args @('opensearch', 'list-domain-names', '--region', $CurrentRegion, '--query', 'DomainNames[].DomainName') -IgnoreError)
    foreach ($domain in $domains) {
        Write-Host "Deleting OpenSearch domain '$domain' in $CurrentRegion ..."
        Invoke-BestEffort -Description "Delete OpenSearch domain $domain" -Action {
            Invoke-AwsRaw -Args @('opensearch', 'delete-domain', '--domain-name', $domain, '--region', $CurrentRegion)
        }
    }
}

function Remove-EfsResources {
    param([Parameter(Mandatory = $true)][string]$CurrentRegion)

    $fileSystems = To-Array (Invoke-AwsJson -Args @('efs', 'describe-file-systems', '--region', $CurrentRegion, '--query', 'FileSystems[].FileSystemId') -IgnoreError)
    foreach ($fileSystemId in $fileSystems) {
        Write-Host "Deleting EFS file system '$fileSystemId' in $CurrentRegion ..."

        $mountTargets = To-Array (Invoke-AwsJson -Args @('efs', 'describe-mount-targets', '--file-system-id', $fileSystemId, '--region', $CurrentRegion, '--query', 'MountTargets[].MountTargetId') -IgnoreError)
        foreach ($mountTargetId in $mountTargets) {
            Invoke-BestEffort -Description "Delete EFS mount target $mountTargetId" -Action {
                Invoke-AwsRaw -Args @('efs', 'delete-mount-target', '--mount-target-id', $mountTargetId, '--region', $CurrentRegion)
            }
        }

        Invoke-BestEffort -Description "Delete EFS file system $fileSystemId" -Action {
            Invoke-AwsRaw -Args @('efs', 'delete-file-system', '--file-system-id', $fileSystemId, '--region', $CurrentRegion)
        }
    }
}

function Remove-EcrRepositories {
    param([Parameter(Mandatory = $true)][string]$CurrentRegion)

    $repositories = To-Array (Invoke-AwsJson -Args @('ecr', 'describe-repositories', '--region', $CurrentRegion, '--query', 'repositories[].repositoryName') -IgnoreError)
    foreach ($repositoryName in $repositories) {
        Write-Host "Deleting ECR repository '$repositoryName' in $CurrentRegion ..."
        Invoke-BestEffort -Description "Delete ECR repository $repositoryName" -Action {
            Invoke-AwsRaw -Args @('ecr', 'delete-repository', '--repository-name', $repositoryName, '--force', '--region', $CurrentRegion)
        }
    }
}

function Remove-CloudWatchLogGroups {
    param([Parameter(Mandatory = $true)][string]$CurrentRegion)

    $logGroups = To-Array (Invoke-AwsJson -Args @('logs', 'describe-log-groups', '--region', $CurrentRegion, '--query', 'logGroups[].logGroupName') -IgnoreError)
    foreach ($logGroupName in $logGroups) {
        Invoke-BestEffort -Description "Delete CloudWatch log group $logGroupName" -Action {
            Invoke-AwsRaw -Args @('logs', 'delete-log-group', '--log-group-name', $logGroupName, '--region', $CurrentRegion)
        }
    }
}

function Remove-CloudFormationStacks {
    param([Parameter(Mandatory = $true)][string]$CurrentRegion)

    $statusFilter = @(
        'CREATE_IN_PROGRESS',
        'CREATE_FAILED',
        'CREATE_COMPLETE',
        'ROLLBACK_IN_PROGRESS',
        'ROLLBACK_FAILED',
        'ROLLBACK_COMPLETE',
        'DELETE_FAILED',
        'UPDATE_IN_PROGRESS',
        'UPDATE_COMPLETE_CLEANUP_IN_PROGRESS',
        'UPDATE_COMPLETE',
        'UPDATE_FAILED',
        'UPDATE_ROLLBACK_IN_PROGRESS',
        'UPDATE_ROLLBACK_FAILED',
        'UPDATE_ROLLBACK_COMPLETE_CLEANUP_IN_PROGRESS',
        'UPDATE_ROLLBACK_COMPLETE',
        'REVIEW_IN_PROGRESS',
        'IMPORT_IN_PROGRESS',
        'IMPORT_COMPLETE',
        'IMPORT_ROLLBACK_IN_PROGRESS',
        'IMPORT_ROLLBACK_FAILED',
        'IMPORT_ROLLBACK_COMPLETE'
    )

    $args = @('cloudformation', 'list-stacks', '--region', $CurrentRegion, '--stack-status-filter') + $statusFilter + @('--query', 'StackSummaries[].StackName')
    $stackNames = To-Array (Invoke-AwsJson -Args $args -IgnoreError)

    foreach ($stackName in $stackNames) {
        Write-Host "Deleting CloudFormation stack '$stackName' in $CurrentRegion ..."
        Invoke-BestEffort -Description "Delete CloudFormation stack $stackName" -Action {
            Invoke-AwsRaw -Args @('cloudformation', 'delete-stack', '--stack-name', $stackName, '--region', $CurrentRegion)
        }
    }
}

function Remove-NonDefaultVpcs {
    param([Parameter(Mandatory = $true)][string]$CurrentRegion)

    $vpcIds = To-Array (Invoke-AwsJson -Args @('ec2', 'describe-vpcs', '--region', $CurrentRegion, '--query', 'Vpcs[?IsDefault==`false`].VpcId') -IgnoreError)
    foreach ($vpcId in $vpcIds) {
        Write-Host "Deleting non-default VPC '$vpcId' in $CurrentRegion ..."

        $vpcEndpoints = To-Array (Invoke-AwsJson -Args @('ec2', 'describe-vpc-endpoints', '--region', $CurrentRegion, '--filters', "Name=vpc-id,Values=$vpcId", '--query', 'VpcEndpoints[].VpcEndpointId') -IgnoreError)
        foreach ($endpointId in $vpcEndpoints) {
            Invoke-BestEffort -Description "Delete VPC endpoint $endpointId" -Action {
                Invoke-AwsRaw -Args @('ec2', 'delete-vpc-endpoints', '--vpc-endpoint-ids', $endpointId, '--region', $CurrentRegion)
            }
        }

        $igwIds = To-Array (Invoke-AwsJson -Args @('ec2', 'describe-internet-gateways', '--region', $CurrentRegion, '--filters', "Name=attachment.vpc-id,Values=$vpcId", '--query', 'InternetGateways[].InternetGatewayId') -IgnoreError)
        foreach ($igwId in $igwIds) {
            Invoke-BestEffort -Description "Detach IGW $igwId from VPC $vpcId" -Action {
                Invoke-AwsRaw -Args @('ec2', 'detach-internet-gateway', '--internet-gateway-id', $igwId, '--vpc-id', $vpcId, '--region', $CurrentRegion)
            }
            Invoke-BestEffort -Description "Delete IGW $igwId" -Action {
                Invoke-AwsRaw -Args @('ec2', 'delete-internet-gateway', '--internet-gateway-id', $igwId, '--region', $CurrentRegion)
            }
        }

        $subnetIds = To-Array (Invoke-AwsJson -Args @('ec2', 'describe-subnets', '--region', $CurrentRegion, '--filters', "Name=vpc-id,Values=$vpcId", '--query', 'Subnets[].SubnetId') -IgnoreError)
        foreach ($subnetId in $subnetIds) {
            Invoke-BestEffort -Description "Delete subnet $subnetId" -Action {
                Invoke-AwsRaw -Args @('ec2', 'delete-subnet', '--subnet-id', $subnetId, '--region', $CurrentRegion)
            }
        }

        $routeTableIds = To-Array (Invoke-AwsJson -Args @('ec2', 'describe-route-tables', '--region', $CurrentRegion, '--filters', "Name=vpc-id,Values=$vpcId", '--query', 'RouteTables[].RouteTableId') -IgnoreError)
        foreach ($routeTableId in $routeTableIds) {
            Invoke-BestEffort -Description "Delete route table $routeTableId" -Action {
                Invoke-AwsRaw -Args @('ec2', 'delete-route-table', '--route-table-id', $routeTableId, '--region', $CurrentRegion)
            }
        }

        $networkAcls = To-Array (Invoke-AwsJson -Args @('ec2', 'describe-network-acls', '--region', $CurrentRegion, '--filters', "Name=vpc-id,Values=$vpcId", '--query', 'NetworkAcls[?IsDefault==`false`].NetworkAclId') -IgnoreError)
        foreach ($aclId in $networkAcls) {
            Invoke-BestEffort -Description "Delete network ACL $aclId" -Action {
                Invoke-AwsRaw -Args @('ec2', 'delete-network-acl', '--network-acl-id', $aclId, '--region', $CurrentRegion)
            }
        }

        $securityGroups = To-Array (Invoke-AwsJson -Args @('ec2', 'describe-security-groups', '--region', $CurrentRegion, '--filters', "Name=vpc-id,Values=$vpcId", '--query', 'SecurityGroups[?GroupName!=`default`].GroupId') -IgnoreError)
        foreach ($securityGroupId in $securityGroups) {
            Invoke-BestEffort -Description "Delete security group $securityGroupId" -Action {
                Invoke-AwsRaw -Args @('ec2', 'delete-security-group', '--group-id', $securityGroupId, '--region', $CurrentRegion)
            }
        }

        Invoke-BestEffort -Description "Delete VPC $vpcId" -Action {
            Invoke-AwsRaw -Args @('ec2', 'delete-vpc', '--vpc-id', $vpcId, '--region', $CurrentRegion)
        }
    }
}

function Remove-S3Buckets {
    $bucketNames = To-Array (Invoke-AwsJson -Args @('s3api', 'list-buckets', '--query', 'Buckets[].Name') -IgnoreError)

    foreach ($bucketName in $bucketNames) {
        Write-Host "Deleting S3 bucket '$bucketName' ..."
        Invoke-BestEffort -Description "Delete objects in S3 bucket $bucketName" -Action {
            Invoke-AwsRaw -Args @('s3', 'rm', "s3://$bucketName", '--recursive')
        }

        Invoke-BestEffort -Description "Delete S3 bucket $bucketName" -Action {
            Invoke-AwsRaw -Args @('s3api', 'delete-bucket', '--bucket', $bucketName)
        }
    }
}

Test-Tool -Name 'aws'

if (-not $Force) {
    Write-Warning 'This script permanently deletes AWS infrastructure resources.'
    $confirmation = Read-Host "Type DELETE to continue"
    if ($confirmation -cne 'DELETE') {
        throw 'Aborted by user.'
    }
}

$targetRegions = Get-TargetRegions -DefaultRegion $Region -UseAllRegions $AllRegions.IsPresent
Write-Host "Regions selected: $($targetRegions -join ', ')"

foreach ($currentRegion in $targetRegions) {
    Write-Host "`n===== Cleanup start for region $currentRegion ====="

    Remove-EksResources -CurrentRegion $currentRegion
    Remove-EcsResources -CurrentRegion $currentRegion
    Remove-AutoScalingGroups -CurrentRegion $currentRegion
    Remove-Ec2Instances -CurrentRegion $currentRegion
    Remove-LoadBalancers -CurrentRegion $currentRegion
    Remove-NatGateways -CurrentRegion $currentRegion
    Remove-ElasticIps -CurrentRegion $currentRegion
    Remove-EbsVolumes -CurrentRegion $currentRegion
    Remove-EfsResources -CurrentRegion $currentRegion
    Remove-RdsResources -CurrentRegion $currentRegion
    Remove-ElastiCacheResources -CurrentRegion $currentRegion
    Remove-OpenSearchResources -CurrentRegion $currentRegion
    Remove-EcrRepositories -CurrentRegion $currentRegion
    Remove-CloudWatchLogGroups -CurrentRegion $currentRegion
    Remove-CloudFormationStacks -CurrentRegion $currentRegion
    Remove-NonDefaultVpcs -CurrentRegion $currentRegion

    Write-Host "===== Cleanup submitted for region $currentRegion ====="
}

if ($DeleteS3) {
    Write-Host "`nDeleting S3 buckets (global service) ..."
    Remove-S3Buckets
}

Write-Host "`nCleanup flow completed."
Write-Host "Run AWS Cost Explorer after resource deletions finish to verify spend drops toward zero."
