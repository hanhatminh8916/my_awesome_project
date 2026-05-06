# Deployment Validation Checklist

## A. Cluster and Namespace

1. Confirm EKS cluster exists and kubeconfig points to correct cluster.
2. Confirm namespaces: agent1, agent2, manager, monitoring.
3. Confirm worker nodes are Ready and schedulable.

## B. Workload Rollout

1. All deployments in agent1 are Available.
2. All deployments in agent2 are Available.
3. Critical manager deployments are Available:
   - central-api-gateway
   - data-aggregation-service
   - alert-service
4. StatefulSets Ready:
   - prometheus
   - opensearch

## C. Service Connectivity

1. agent order service can reach inventory and product service.
2. revenue service can reach order service.
3. manager data aggregation endpoint is reachable from revenue services.
4. central-api-gateway endpoints respond with HTTP 200 on health checks.

## D. Metrics and Logs

1. Prometheus UI reachable and scrape targets UP.
2. Grafana UI reachable and Prometheus datasource healthy.
3. OpenSearch Dashboards reachable.
4. Logs from agent1/agent2/manager appear in index pattern apps-*.

## E. Alerting and AI Flow

1. alert-service can query Prometheus and OpenSearch.
2. OpenAI key loaded from secret and request succeeds.
3. SMTP auth succeeds using Gmail app password in secret.
4. Test incident triggers one email alert with summary and recommended actions.

## F. Security

1. No plaintext credentials in YAML, ConfigMap, or repo.
2. Kubernetes Secrets exist in expected namespaces.
3. Service accounts use IRSA annotations.
4. Grafana admin password rotated from default placeholder.

## G. Exit Criteria (Go/No-Go)

Go if all sections A-F pass and there are no CrashLoopBackOff pods in agent/manager/monitoring.
No-Go if any critical component (gateway, alert-service, prometheus, opensearch) is unavailable.
