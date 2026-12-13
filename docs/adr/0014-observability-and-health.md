# ADR-0014: Use Structured Logs, Trace Correlation and Cautious Health Checks

- **Status:** Documented prototype choice
- **Recorded:** 2026-12-13
- **Relevant areas:** Operations and platform engineering

## Context

The application spans web apps, APIs and background workers. Troubleshooting
must follow a request across HTTP boundaries and distinguish process health
from dependency health. Health probes can also create dependency load or
restart storms if they check the wrong resources.

## Decision

- Use structured .NET logging and avoid request bodies, credentials or
  unnecessary personal data.
- Propagate W3C trace and span identifiers through HTTP calls.
- Emit request route, status and duration and worker processing outcomes.
- Retain prototype logs in Log Analytics for 30 days.
- Provide `/health/live` for basic process liveness.
- Provide `/health/ready`; Mortgage API readiness queries its repository,
  including SQL when SQL-backed. Other HTTP readiness checks are process-oriented.
- Keep HTTP liveness independent of SQL and downstream APIs.
- Gate customer and staff deep checks behind an operator key or staff
  authentication; internal API health endpoints rely on internal ingress.
- Optionally export OpenTelemetry traces to a trusted HTTPS OTLP collector.

The default OpenTelemetry setting is off. Metrics are emitted but no metrics
exporter is configured in the prototype.

## Rationale

Trace context makes distributed requests diagnosable. Liveness independent of
SQL prevents a database outage from causing a container restart loop. Readiness
can stop traffic without representing the complete application journey.

Operator deep checks allow controlled diagnostics at the web boundary.
Internal API health endpoints are anonymous at the application layer and rely
on internal ingress. Deep checks can wake replicas and SQL; Mortgage readiness
can also query SQL whenever the warm-mode platform probe runs.

## Consequences

### Positive

- Operators can correlate a user journey by trace ID.
- Process and dependency failures can be distinguished.
- Database outages do not directly trigger liveness restarts.
- Optional tracing can be enabled without making it a mandatory dependency.

### Negative

- Trace metadata can still expose operational information.
- Log correlation does not replace metrics or synthetic end-to-end journeys.
- The existing log pipeline does not validate notification or staff sign-in flows.
- A 30-day workspace is not a production evidence-retention policy.

## Alternatives considered

### Dependency checks in every platform probe

Not implemented for every probe. Liveness remains independent of dependencies,
but Mortgage readiness does query its repository. Production readiness design
must account for outage propagation and query frequency.

### No health checks

Rejected because Container Apps require a reliable traffic and liveness signal,
especially in warm mode.

### Always-on OpenTelemetry export

Rejected because a collector and retention policy were not yet separately
operated and because collector traffic adds cost and data-handling risk.

