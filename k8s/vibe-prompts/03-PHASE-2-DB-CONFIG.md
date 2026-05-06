# Phase 2 Prompt - Database + App Config Foundation

```text
Use the Prompt Contract below, then execute this phase.

[PASTE CONTRACT FROM 00-PROMPT-CONTRACT.md]

TASK:
Prepare DB and app config foundation for all microservices.

CONTEXT:
- Services are Spring Boot.
- Architecture has 8 agent services total (4 in agent1 + 4 in agent2) plus manager services.
- We need stable config conventions across namespaces.

REQUIREMENTS:
1) Create/update template manifests:
   - k8s/agent1/secret.yaml (template only, no real values)
   - k8s/agent2/secret.yaml (template only, no real values)
   - k8s/manager/secret.yaml (template only, no real values)
2) Create config conventions for each namespace:
   - DB host/port/name/user from Secret/ConfigMap
   - SPRING_PROFILES_ACTIVE
   - management endpoints for Prometheus scraping
3) Generate a DB matrix document:
   - docs/DB_MAPPING.md listing db name per service
4) Ensure JDBC SSL flags and connection pool settings are included as safe defaults.
5) Include migration strategy guidance (if schema init is needed).

VALIDATION REQUIRED:
- kubectl get secret -n agent1
- kubectl get secret -n agent2
- kubectl get secret -n manager
- sample kubectl exec command to verify env wiring inside one pod
```
