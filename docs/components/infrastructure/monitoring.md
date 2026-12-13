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
| where Log_s contains "HTTP " and Log_s matches regex @"returned 5[0-9]{2} in "
| project TimeGenerated, ContainerAppName_s, Log_s
```

## Health

Mortgage API readiness queries its repository, including SQL when SQL-backed.
Other web/API readiness endpoints do not prove dependency availability.
Customer and staff deep checks are restricted; internal API checks rely on
internal ingress. Deep checks can wake replicas and SQL.

## Alerts

Optional alert:

- more than four matching HTTP 5xx log events in five minutes
- five-minute query schedule
- email action group
- the alert rule/action group can remain after clearing `alertEmail` in an
  incremental deployment; disable or delete the resources if no longer wanted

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

