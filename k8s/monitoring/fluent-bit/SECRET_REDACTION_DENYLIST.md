# Secret Redaction Denylist for Logs

Use this denylist to prevent sensitive values from reaching OpenSearch.

## Patterns to redact

- `authorization`
- `x-api-key`
- `api_key`
- `apikey`
- `token`
- `access_token`
- `refresh_token`
- `secret`
- `password`
- `passwd`
- `smtp_password`
- `openai_api_key`
- `aws_access_key_id`
- `aws_secret_access_key`
- `session_token`
- `private_key`

## Fluent Bit filter intent

1. Parse JSON logs where possible.
2. Remove or mask matching keys before output plugin.
3. Keep only metadata needed for diagnostics.

## Validation

1. Emit a test log containing fake secret markers.
2. Query OpenSearch and confirm values are redacted.
3. Confirm keys are absent in OpenSearch Dashboards discover view.

## Notes

- Apply redaction in both app logger and collector.
- Redaction should happen before logs are sent to network output.
