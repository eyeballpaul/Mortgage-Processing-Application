# Log Analytics and Monitoring

## Purpose

The prototype centralizes container logs and optional log alerts.

## Prototype

- One Log Analytics workspace
- 30-day retention
- PerGB2018 ingestion
- Container Console logs
- Optional Azure Monitor 5xx scheduled query
- Optional OTLP trace export
- No configured metrics exporter

## Logging

HTTP applications and workers use structured Serilog.
Request logs include route, status, duration and W3C trace/span context.
HTTP clients propagate correlation context.

Do not log:

- API keys
- bearer tokens
- client secrets
- passwords
- full sensitive applicant values
- unnecessary request bodies

## Query examples

Search for a trace:

```kusto
ContainerAppConsoleLogs_CL
| where TimeGenerated > ago(1h)
| where Log_s contains "<trace-id>"
| project TimeGenerated, ContainerAppName_s, Log_s
```

Search recent 5xx responses:

```kusto
ContainerAppConsoleLogs_CL
| where TimeGenerated > ago(15m)
| where Log_s has "StatusCode"
| project TimeGenerated, ContainerAppName_s, Log_s
```

## Health

Platform probes are lightweight and do not query dependencies.
Deep checks require authorization and can wake replicas and SQL.

## Alerts

Optional alert:

- repeated 5xx log events
- five-minute query schedule
- email action group
- clears only with explicit resource deletion

It does not prove that all application logs or availability checks are healthy.

## Cost

- Ingestion volume
- Retention
- Scheduled query alert
- Action group delivery
- Optional OTLP collector and vendor ingestion

## Production replacement

- Bank-approved SIEM and central monitoring
- Synthetic customer and staff journeys
- Replica, SQL, Blob, queue and dead-letter alerts
- Security anomaly and privileged-action alerts
- Alert ownership and escalation
- Security and privacy retention policy
- Independent availability monitoring
- Tested alert delivery

