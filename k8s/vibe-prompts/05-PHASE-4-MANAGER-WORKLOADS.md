# Phase 4 Prompt - Manager Workloads + Gateway

```text
Use the Prompt Contract below, then execute this phase.

[PASTE CONTRACT FROM 00-PROMPT-CONTRACT.md]

TASK:
Generate manager namespace manifests including gateway and control services.

CONTEXT:
- Namespace: manager
- Services: central-api-gateway, data-aggregation-service, central-analytics-service,
  alert-service, automation-action-service, report-service, master-data-service
- Manager orchestrates and observes agent1 + agent2.

REQUIREMENTS:
1) Create files:
   - k8s/manager/central-api-gateway.yaml
   - k8s/manager/data-aggregation-service.yaml
   - k8s/manager/central-analytics-service.yaml
   - k8s/manager/alert-service.yaml
   - k8s/manager/automation-action-service.yaml
   - k8s/manager/report-service.yaml
   - k8s/manager/master-data-service.yaml
2) central-api-gateway.yaml should include Ingress with ALB annotations suitable for EKS.
3) alert-service manifest must wire env vars for:
   - OpenAI endpoint/model/api key from Secret
   - Prometheus base URL
   - OpenSearch URL/index pattern
   - SMTP host/port/username/password from Secret
4) Add startup ordering guidance (readiness gates and dependency retries).
5) Include PDB and HPA for critical manager services.

VALIDATION REQUIRED:
- kubectl rollout status in manager namespace
- kubectl get ingress -n manager
- curl/Invoke-WebRequest health endpoint via port-forward and via ALB DNS
```
