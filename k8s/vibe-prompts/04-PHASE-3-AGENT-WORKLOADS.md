# Phase 3 Prompt - Agent1 + Agent2 Workloads

```text
Use the Prompt Contract below, then execute this phase.

[PASTE CONTRACT FROM 00-PROMPT-CONTRACT.md]

TASK:
Generate deployable manifests for all agent workloads.

CONTEXT:
- Namespaces: agent1, agent2
- Services per agent: inventory-service, product-service, order-service, revenue-service
- Total workloads in this phase: 8 deployments + 8 services + optional HPAs/PDBs

REQUIREMENTS:
1) Create files:
   - k8s/agent1/inventory-service.yaml
   - k8s/agent1/product-service.yaml
   - k8s/agent1/order-service.yaml
   - k8s/agent1/revenue-service.yaml
   - k8s/agent2/inventory-service.yaml
   - k8s/agent2/product-service.yaml
   - k8s/agent2/order-service.yaml
   - k8s/agent2/revenue-service.yaml
2) Each file should include:
   - ConfigMap (if needed)
   - Deployment (with requests/limits, readiness/liveness probes)
   - Service (ClusterIP)
   - HPA (cpu + memory)
3) Use image placeholders from ECR mapping generated in phase 1.
4) Add PodDisruptionBudget and anti-affinity guidance for resilience.
5) Keep service names and ports consistent with current repo conventions.

VALIDATION REQUIRED:
- kubectl apply dry-run server examples
- kubectl rollout status for each deployment
- kubectl get svc -n agent1 and -n agent2
- kubectl top pods (if metrics-server exists)
```
