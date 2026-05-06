# Phase 0 Prompt - Security Baseline (Run First)

```text
Use the Prompt Contract below, then execute this phase.

[PASTE CONTRACT FROM 00-PROMPT-CONTRACT.md]

TASK:
Prepare security baseline before any deployment work.

CONTEXT:
- Workspace root: J:/mana2
- Existing files include:
  - k8s/PHASE4-DEPLOYMENT-README.md
  - k8s/aws/service-accounts.yaml
  - k8s/scripts/eks-setup.ps1
  - k8s/scripts/eks-setup.sh
- We will deploy microservices to AWS EKS.

REQUIREMENTS:
1) Replace all real secret values with placeholders in docs/scripts if found.
2) Create a SECURITY_ROTATION_CHECKLIST.md file with exact rotation steps for:
   - AWS access key
   - OpenAI API key
   - Gmail app password
3) Create a secrets bootstrapping script for PowerShell at k8s/scripts/bootstrap-secrets.ps1 that:
   - Creates Kubernetes Secrets for db credentials, openai key, smtp creds
   - Uses parameters (no hardcoded secret values)
4) Add guidance to use IRSA for AWS access instead of static keys in pods.
5) Add a denylist note for logging filters to prevent secret leakage.

OUTPUT STRICTNESS:
- Include complete file contents.
- Use placeholders like <AWS_ACCESS_KEY_ID>, <OPENAI_API_KEY>, <GMAIL_APP_PASSWORD>.
- No real credentials in any output.

VALIDATION REQUIRED:
- Provide kubectl commands to verify secret objects exist in namespaces: agent1, agent2, manager.
- Provide grep/select-string checks to ensure no hardcoded keys remain.
```
