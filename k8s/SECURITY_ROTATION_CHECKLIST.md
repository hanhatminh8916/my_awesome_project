# Security Rotation Checklist (Phase 0)

## Immediate Actions

1. Disable and delete any exposed AWS access key.
2. Generate a new AWS access key only if absolutely required.
3. Revoke and recreate Gmail App Password used by alerting.
4. Rotate OpenAI API key.
5. Replace any local exported credentials in active terminals and CI variables.

## AWS Key Rotation (PowerShell)

```powershell
# 1) Identify current user
aws sts get-caller-identity

# 2) List keys and deactivate compromised key
aws iam list-access-keys --user-name <IAM_USER>
aws iam update-access-key --user-name <IAM_USER> --access-key-id <OLD_KEY_ID> --status Inactive

# 3) Create new key (store securely, do not commit)
aws iam create-access-key --user-name <IAM_USER>

# 4) Configure local profile
aws configure --profile default

# 5) Delete old key after verification
aws iam delete-access-key --user-name <IAM_USER> --access-key-id <OLD_KEY_ID>
```

## OpenAI Key Rotation

1. Create a new API key in OpenAI dashboard.
2. Update Kubernetes secret in manager namespace.
3. Restart alert service deployment.

```powershell
kubectl delete secret openai-api -n manager --ignore-not-found=true
kubectl create secret generic openai-api -n manager --from-literal=OPENAI_API_KEY=<OPENAI_API_KEY>
kubectl rollout restart deployment/alert-service -n manager
```

## Gmail App Password Rotation

1. Revoke old app password in Google account security settings.
2. Generate a new app password for alerting mailbox.
3. Update Kubernetes secret and restart alert service.

```powershell
kubectl delete secret smtp-config -n manager --ignore-not-found=true
kubectl create secret generic smtp-config -n manager `
  --from-literal=SMTP_HOST=smtp.gmail.com `
  --from-literal=SMTP_PORT=587 `
  --from-literal=SMTP_USERNAME=<GMAIL_USERNAME> `
  --from-literal=SMTP_PASSWORD=<GMAIL_APP_PASSWORD> `
  --from-literal=SMTP_FROM=<GMAIL_FROM_ADDRESS> `
  --from-literal=SMTP_TO=<GMAIL_TO_ADDRESS>
kubectl rollout restart deployment/alert-service -n manager
```

## Repository and Runtime Scan

```powershell
# Search for common secret markers
Get-ChildItem -Recurse -File | Select-String -Pattern 'AKIA|ASIA|AWS_SECRET_ACCESS_KEY|OPENAI_API_KEY|SMTP_PASSWORD|sk-' -CaseSensitive:$false

# Verify no plaintext secret files are tracked
git status --short
```

## Ongoing Guardrails

1. Keep all runtime secrets in Kubernetes Secrets or external secret manager.
2. Use IRSA for AWS permissions in pods; avoid static AWS keys in containers.
3. Prevent secrets from being logged by application and log collector filters.
4. Add periodic secret rotation (every 60-90 days).
