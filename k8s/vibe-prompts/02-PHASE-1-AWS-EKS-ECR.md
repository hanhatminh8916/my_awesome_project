# Phase 1 Prompt - AWS EKS + ECR Foundation

```text
Use the Prompt Contract below, then execute this phase.

[PASTE CONTRACT FROM 00-PROMPT-CONTRACT.md]

TASK:
Generate or update AWS/EKS bootstrap scripts and foundational k8s manifests.

CONTEXT:
- We deploy to AWS us-east-1.
- Existing files:
  - k8s/scripts/eks-setup.ps1
  - k8s/scripts/eks-setup.sh
  - k8s/aws/service-accounts.yaml
- Need idempotent setup for repeated runs.

REQUIREMENTS:
1) Create/update files:
   - k8s/namespaces/namespaces.yaml
   - k8s/aws/storageclass.yaml (gp3, encrypted, WaitForFirstConsumer, Retain)
   - k8s/scripts/ecr-build-push.ps1
   - k8s/scripts/deploy-apps.ps1 (scaffold, phase-aware)
2) ecr-build-push.ps1 must:
   - Build all service images from agent1/, agent2/, manager/
   - Create ECR repos if missing
   - Push with tag param <IMAGE_TAG>
   - Output a mapping table: service -> image URI
3) Ensure service account guidance aligns with IRSA and existing service-accounts.yaml.
4) Add preflight checks in scripts:
   - aws, kubectl, docker availability
   - current AWS account + region
   - cluster reachable

VALIDATION REQUIRED:
- aws eks list-clusters
- kubectl get ns
- aws ecr describe-repositories (subset)
- show expected script outputs for success/failure paths
```
