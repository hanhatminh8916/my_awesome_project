# Phase 7 Prompt - Validation, SRE Runbook, and Rollback

```text
Use the Prompt Contract below, then execute this phase.

[PASTE CONTRACT FROM 00-PROMPT-CONTRACT.md]

TASK:
Generate final verification checklist and operations runbook.

CONTEXT:
- System includes agent1, agent2, manager, monitoring, and LLM alerting.
- Need production readiness checks and incident procedures.

REQUIREMENTS:
1) Create files:
   - docs/DEPLOYMENT_VALIDATION_CHECKLIST.md
   - docs/SRE_RUNBOOK.md
   - docs/ROLLBACK_PLAYBOOK.md
2) Validation checklist must cover:
   - pod health and rollout status
   - service connectivity across namespaces
   - metrics visibility in Prometheus/Grafana
   - logs visibility in OpenSearch Dashboards
   - alert delivery to Gmail
3) Runbook must include at least these incidents:
   - one service crash loop
   - DB connection failure
   - OpenSearch unavailable
   - Prometheus scrape gaps
   - OpenAI timeout/errors
   - SMTP auth failure
4) Rollback playbook must include:
   - kubectl rollout undo paths
   - image tag rollback strategy
   - safe restore sequence by dependency order

VALIDATION REQUIRED:
- include a final go/no-go matrix
- include measurable SLO acceptance thresholds
- include weekly operations checklist
```
