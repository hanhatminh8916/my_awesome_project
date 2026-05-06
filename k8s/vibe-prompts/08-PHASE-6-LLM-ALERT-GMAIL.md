# Phase 6 Prompt - LLM Incident Reasoning + Gmail Alert

```text
Use the Prompt Contract below, then execute this phase.

[PASTE CONTRACT FROM 00-PROMPT-CONTRACT.md]

TASK:
Implement incident detection + LLM reasoning + email alert flow.

CONTEXT:
- manager/alertService exists and should be wired to:
  - Prometheus metrics
  - OpenSearch logs
  - OpenAI API
  - Gmail SMTP
- Trigger conditions include 4xx/5xx spikes, service down, abnormal traffic.

REQUIREMENTS:
1) Update or generate alert-service config for:
   - anomaly polling interval
   - Prometheus and OpenSearch query windows
   - OpenAI model and timeout
   - SMTP sender and recipients from Secret
2) Generate alert decision policy with:
   - severity levels (info/warn/critical)
   - dedup key and cooldown window
   - max alert rate per time window
3) Add prompt template sent to OpenAI including:
   - metrics summary
   - representative logs
   - impacted services
   - requested output schema (root cause guess, confidence, next actions)
4) Add email template with:
   - incident summary
   - probable root cause
   - suggested immediate steps
   - links to Grafana/OpenSearch dashboards
5) Include fallback behavior when OpenAI API is unavailable.

VALIDATION REQUIRED:
- synthetic failure test plan (force 5xx, stop one service, traffic spike)
- expected alert output examples
- commands/log checks proving alert pipeline works end-to-end
```
