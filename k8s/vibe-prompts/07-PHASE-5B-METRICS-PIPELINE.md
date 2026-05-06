# Phase 5B Prompt - Metrics Pipeline (Prometheus + Grafana)

```text
Use the Prompt Contract below, then execute this phase.

[PASTE CONTRACT FROM 00-PROMPT-CONTRACT.md]

TASK:
Build metrics stack with Prometheus and Grafana.

CONTEXT:
- Namespace: monitoring
- Services expose Spring Boot Actuator/Prometheus endpoints.
- Need scraping for agent1, agent2, manager namespaces.

REQUIREMENTS:
1) Create files:
   - k8s/monitoring/prometheus/rbac.yaml
   - k8s/monitoring/prometheus/configmap.yaml
   - k8s/monitoring/prometheus/pvc.yaml
   - k8s/monitoring/prometheus/statefulset.yaml
   - k8s/monitoring/prometheus/service.yaml
   - k8s/monitoring/grafana/pvc.yaml
   - k8s/monitoring/grafana/deployment.yaml
   - k8s/monitoring/grafana/service.yaml
2) Prometheus scrape configs should include jobs per namespace and manager critical services.
3) Grafana should auto-provision Prometheus datasource.
4) Include baseline dashboards/queries for:
   - request rate
   - 4xx/5xx rate
   - JVM memory/cpu
   - pod restarts and unavailable replicas

VALIDATION REQUIRED:
- kubectl rollout status for prometheus and grafana
- port-forward commands and expected UI checks
- PromQL examples with expected signal interpretation
```
