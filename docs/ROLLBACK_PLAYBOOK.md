# Rollback Playbook

## Golden Rules

1. Roll back from edge to core dependencies only when needed.
2. Keep one known-good image tag for each service.
3. Roll back in small batches and validate after each step.

## 1) Deployment Rollback (single service)

1. Identify bad revision.
2. Roll back deployment.
3. Wait rollout and run health checks.

Commands:
- kubectl rollout history deployment/<name> -n <ns>
- kubectl rollout undo deployment/<name> -n <ns>
- kubectl rollout status deployment/<name> -n <ns>

## 2) Image Tag Rollback

1. Set deployment image to last known-good tag.
2. Verify pod start and readiness.

Command:
- kubectl set image deployment/<name> <container>=<ecr>/<image>:<good-tag> -n <ns>

## 3) Monitoring Stack Rollback

Order:
1. Grafana
2. Fluent Bit
3. OpenSearch Dashboards
4. OpenSearch
5. Prometheus

Reason: preserve core telemetry data path while reverting UI/collectors first.

## 4) Manager Layer Rollback

Order:
1. central-api-gateway
2. alert-service
3. data-aggregation-service
4. remaining manager services

## 5) Full Environment Rollback (Last Resort)

1. Suspend external traffic (Ingress/Gateway).
2. Roll back manager services.
3. Roll back agent services.
4. Restore monitoring components if affected.
5. Re-enable traffic after passing health checks.

## 6) Post-Rollback Validation

1. No CrashLoopBackOff pods.
2. Core APIs return healthy status.
3. Prometheus targets UP.
4. OpenSearch indices receiving logs.
5. Alert email path operational.
