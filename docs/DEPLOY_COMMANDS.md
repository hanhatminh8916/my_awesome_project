# Deploy Commands (PowerShell)

## 1) Verify AWS and EKS

```powershell
aws sts get-caller-identity
aws eks list-clusters --region us-east-1
```

If the expected cluster is missing, create/recreate it first (using your cluster setup script).

## 2) Build and push images

```powershell
Set-Location J:\mana2\k8s\scripts
$env:AWS_REGION = 'us-east-1'
$env:IMAGE_TAG = 'phase4-20260411'
.\ecr-build-push.ps1 -Region $env:AWS_REGION -ImageTag $env:IMAGE_TAG
```

## 3) Bootstrap runtime secrets

```powershell
Set-Location J:\mana2\k8s\scripts

$agent1Cred = Get-Credential -Message 'Agent1 DB credential'
$agent2Cred = Get-Credential -Message 'Agent2 DB credential'
$smtpCred = Get-Credential -Message 'SMTP credential'
$openAiSecure = Read-Host 'OPENAI_API_KEY' -AsSecureString

.\bootstrap-secrets.ps1 `
  -Agent1DbHost '<AGENT1_DB_HOST>' `
  -Agent1DbCredential $agent1Cred `
  -Agent2DbHost '<AGENT2_DB_HOST>' `
  -Agent2DbCredential $agent2Cred `
  -OpenAiApiKey $openAiSecure `
  -SmtpCredential $smtpCred `
  -SmtpFrom '<ALERT_FROM_EMAIL>' `
  -SmtpTo '<ALERT_TO_EMAIL>' `
  -CreateNamespaces
```

## 4) Deploy app stack (render placeholders + apply)

```powershell
Set-Location J:\mana2\k8s\scripts
$account = aws sts get-caller-identity --query Account --output text
$registry = "$account.dkr.ecr.us-east-1.amazonaws.com"

.\deploy-apps.ps1 `
  -ClusterName 'microservices-cluster' `
  -Region 'us-east-1' `
  -ImageTag 'phase4-20260411' `
  -EcrRegistry $registry `
  -AcmCertArn '<ACM_CERT_ARN>' `
  -GrafanaAdminPassword '<GRAFANA_ADMIN_PASSWORD>'
```

## 5) Deploy monitoring stack with rollout checks

```powershell
Set-Location J:\mana2\k8s\scripts
.\deploy-monitoring.ps1 `
  -ClusterName 'microservices-cluster' `
  -Region 'us-east-1' `
  -GrafanaAdminPassword '<GRAFANA_ADMIN_PASSWORD>'
```

## 6) Post-deploy checks

```powershell
kubectl get deploy -n agent1
kubectl get deploy -n agent2
kubectl get deploy -n manager
kubectl get pods -n monitoring
kubectl get ingress -n manager
```

## 7) Dry-run validation when cluster is unavailable

```powershell
Set-Location J:\mana2\k8s\scripts
.\deploy-apps.ps1 `
  -DryRun `
  -SkipClusterCheck `
  -SkipServiceAccounts `
  -ImageTag 'phase4-20260411' `
  -EcrRegistry '123456789012.dkr.ecr.us-east-1.amazonaws.com' `
  -AcmCertArn 'arn:aws:acm:us-east-1:123456789012:certificate/placeholder'
```
