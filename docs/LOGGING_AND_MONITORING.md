# Logging and monitoring

The prototype sends Container Apps console logs to a shared Log Analytics
workspace with 30-day retention. HTTP request logs include route, status,
duration and trace/span context; workers log processing and failures. Avoid
logging credentials, request bodies and unnecessary personal data. Search by
trace or event ID rather than applicant details.

In the workspace's Logs view, select the correct subscription and workspace.
For example:

```kusto
ContainerAppConsoleLogs_CL
| where TimeGenerated > ago(1h)
| where Log_s contains "<trace-id>"
| project TimeGenerated, ContainerAppName_s, Log_s
| order by TimeGenerated desc
```

The deployed optional alert uses the following rendered HTTP log pattern. This
query finds matching 5xx events, not all failures or an availability outage:

```kusto
ContainerAppConsoleLogs_CL
| where TimeGenerated > ago(15m)
| where Log_s contains "HTTP " and Log_s matches regex @"returned 5[0-9]{2} in "
| project TimeGenerated, ContainerAppName_s, Log_s
| order by TimeGenerated desc
```

Check workspace schema and ingestion in the actual deployment before relying
on a query. Logs and alerts may be delayed or absent. The application can
optionally send Serilog events to Application Insights if an
`ApplicationInsights:ConnectionString` is configured; do not assume that
option is enabled or that it supplies complete request/dependency telemetry.

Document analysis failures are returned as safe unavailable responses. The API
logs a warning if deletion of an Azure analysis operation result cannot be
confirmed. It does not log document contents or extracted values. There is no
dedicated alert for Document Intelligence failures, quota, deletion outcomes
or classifier quality; see the
[Document Intelligence component runbook](components/infrastructure/document-intelligence.md).

## Alerts and tracing

When alerts are deployed and `alertEmail` is set, the template configures an
optional paid scheduled query: more than four matching HTTP 5xx events in a
five-minute window, evaluated every five minutes, with an email action group.
Verify that it exists and that notification delivery works. Clearing the
setting in an incremental deployment does not necessarily remove existing
alert resources; disable or delete them explicitly if no longer wanted.

OTLP trace export is off by default. When configured, it sends sampled HTTP
server/client spans to a separately operated trusted collector. The endpoint
must use HTTPS outside Development; review data handling and costs first.
The deployment does not configure a metrics exporter. Neither logs nor the
optional alert establish uptime, delivery or complete customer journeys.

## Investigate

1. Establish impact and time, then inspect the relevant app revision, logs,
   dependency health and recent changes. See [health checks](HEALTH_CHECKS.md).
2. For notifications, inspect unpublished SQL outbox rows, wake-up and
   notification queues, dead letters and worker state before replay. Follow
   [notification operations](azure-advanced-deployment.md#monitoring-retries-and-cost).
3. Escalate unresolved issues and record the outcome; there is no configured
   production on-call or escalation service in this prototype.

Production needs independent availability and synthetic journey monitoring,
SQL and queue metrics, dead-letter and oldest-outbox alerts, security
monitoring, named owners, tested escalation and approved retention.
