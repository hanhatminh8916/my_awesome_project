# Phase 5A Prompt - Logging Pipeline (Fluent Bit -> OpenSearch -> OpenSearch Dashboards)

```text
Use the Prompt Contract below, then execute this phase.

[PASTE CONTRACT FROM 00-PROMPT-CONTRACT.md]

TASK:
Build logging stack using Fluent Bit and OpenSearch (NOT ELK naming).

CONTEXT:
- Namespace: monitoring
- Target pipeline: pod logs -> Fluent Bit DaemonSet -> OpenSearch -> OpenSearch Dashboards
- We need structured logs and searchable indices for app namespaces.

REQUIREMENTS:
1) Create files:
   - k8s/monitoring/fluent-bit/fluent-bit-configmap.yaml
   - k8s/monitoring/fluent-bit/fluent-bit-daemonset.yaml
   - k8s/monitoring/opensearch/opensearch.yaml
   - k8s/monitoring/opensearch/dashboards.yaml
2) Fluent Bit config must:
   - collect container logs from /var/log/containers
   - enrich with kubernetes metadata
   - route logs from agent1, agent2, manager namespaces
   - parse JSON logs when possible
3) OpenSearch should include persistence and resource limits.
4) Dashboards should expose service for port-forward or ingress-based access.
5) Add index naming convention: apps-YYYY.MM.DD or equivalent stable pattern.

VALIDATION REQUIRED:
- kubectl rollout status ds/fluent-bit -n monitoring
- kubectl rollout status sts/opensearch -n monitoring (or deployment if chosen)
- sample query command to verify logs indexed
- dashboard access check command
```
