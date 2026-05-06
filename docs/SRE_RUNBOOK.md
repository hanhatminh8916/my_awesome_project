# SRE Runbook

## 1) Service CrashLoopBackOff

1. Check pod describe and previous logs.
2. Verify image tag and pull permissions.
3. Verify required secrets and env variables.
4. Roll back deployment if root cause not fixed quickly.

Commands:
- kubectl get pods -n <ns>
- kubectl describe pod <pod> -n <ns>
- kubectl logs <pod> -n <ns> --previous
- kubectl rollout undo deployment/<name> -n <ns>

## 2) Database Connection Failures

1. Verify DB host/port and network path.
2. Validate DB credentials from secret.
3. Verify DB instance health and max connections.

Commands:
- kubectl get secret db-credentials -n <ns> -o yaml
- kubectl logs deploy/<service> -n <ns>

## 3) Prometheus Not Scraping

1. Check prometheus pod status and configmap mount.
2. Verify target pod annotations.
3. Verify RBAC permissions.

Commands:
- kubectl get pods -n monitoring
- kubectl logs statefulset/prometheus -n monitoring
- kubectl get cm prometheus-config -n monitoring -o yaml

## 4) OpenSearch Unavailable

1. Check PVC binding and disk pressure.
2. Check opensearch container memory limits.
3. Check OpenSearch service and DNS.

Commands:
- kubectl get pvc -n monitoring
- kubectl describe pod opensearch-0 -n monitoring
- kubectl logs opensearch-0 -n monitoring

## 5) OpenAI Timeout/Error in alert-service

1. Verify OPENAI_API_KEY secret value exists.
2. Verify egress and DNS from manager namespace.
3. Reduce model timeout or add retries with backoff.

Commands:
- kubectl get secret openai-api -n manager -o yaml
- kubectl logs deploy/alert-service -n manager

## 6) Gmail SMTP Failure

1. Validate SMTP username/app password.
2. Confirm STARTTLS and auth flags expected by provider.
3. Confirm sender/recipient addresses are valid.

Commands:
- kubectl get secret smtp-config -n manager -o yaml
- kubectl logs deploy/alert-service -n manager

## 7) High Traffic / Elevated 5xx

1. Check HPA scaling events and limits.
2. Increase replicas for impacted services.
3. Inspect dependency bottlenecks (DB, downstream services).
4. Trigger incident summary email through alert-service pipeline.

Commands:
- kubectl get hpa -A
- kubectl top pods -A
- kubectl describe hpa <name> -n <ns>
