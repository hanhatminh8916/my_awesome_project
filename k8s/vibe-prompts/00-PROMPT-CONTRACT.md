# Prompt Contract (Use this in every phase)

Copy this contract to the top of every phase prompt.

```text
You are a senior platform engineer. Generate production-ready artifacts for this repo.

MANDATORY OUTPUT FORMAT:
1) Preconditions
2) Inputs Required (with placeholders only)
3) Files to create/update
4) Full file content (no pseudo code)
5) Commands to run (PowerShell first, Bash optional)
6) Validation commands and expected results
7) Rollback steps
8) Risks and mitigations

CONSTRAINTS:
- Architecture: agent1 + agent2 + manager microservices on AWS EKS.
- Logs stack must be Fluent Bit -> OpenSearch -> OpenSearch Dashboards (do NOT use ELK naming).
- Metrics stack must be Prometheus + Grafana.
- LLM flow: detect anomalies/errors -> send context to OpenAI -> alertService consumes result -> send Gmail alert.
- No hardcoded credentials.
- Use Kubernetes Secrets and IRSA.
- Keep naming consistent with existing services and namespaces.
- Preserve compatibility with existing files in k8s/, manager/, agent1/, agent2/.

QUALITY BAR:
- Every YAML must be kubectl-apply ready.
- Every script must be executable on Windows PowerShell.
- Include resource requests/limits, probes, and basic availability safeguards.
```
