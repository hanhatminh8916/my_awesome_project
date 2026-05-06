# Vibe Prompt Pack for AWS + K8s Implementation

This folder contains phased prompts so you can run implementation step-by-step with ChatGPT/o-series.

## Execution Order

1. 00-PROMPT-CONTRACT.md
2. 01-PHASE-0-SECURITY.md
3. 02-PHASE-1-AWS-EKS-ECR.md
4. 03-PHASE-2-DB-CONFIG.md
5. 04-PHASE-3-AGENT-WORKLOADS.md
6. 05-PHASE-4-MANAGER-WORKLOADS.md
7. 06-PHASE-5A-LOGGING-PIPELINE.md
8. 07-PHASE-5B-METRICS-PIPELINE.md
9. 08-PHASE-6-LLM-ALERT-GMAIL.md
10. 09-PHASE-7-VALIDATION-RUNBOOK.md

## Rules

- Run one phase at a time.
- Do not continue if validation in current phase fails.
- Never put real secrets in prompt output.
- Use placeholders and Kubernetes Secrets only.

## Current Architecture Scope

- agent1: inventoryService, productService, orderService, revenueService
- agent2: inventoryService, productService, orderService, revenueService
- manager controls agent1 and agent2 and includes alertService
- Deploy with Docker + Kubernetes on AWS EKS
- Logs: Fluent Bit -> OpenSearch -> OpenSearch Dashboards
- Metrics: Prometheus + Grafana
- AI: OpenAI API for anomaly/error reasoning, then alertService sends Gmail alerts
