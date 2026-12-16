# Health checks

Health checks are diagnostics, not proof that a complete journey works. The
APIs have internal ingress in Azure; use an authorized route inside the
environment rather than assuming they have public URLs.

| Component | Liveness and readiness | Deeper checks and access |
| --- | --- | --- |
| Customer Web | Process-only; bypasses session middleware | `/health/dependencies` checks Mortgage dependencies; `/health/deep` also checks the session store. Both require the operator key and are rate-limited. |
| Staff Web | Process-only | `/health/deep` requires staff authentication |
| Mortgage API | Liveness is process-only; readiness invokes the mortgage repository, including SQL when SQL-backed | `/health/dependencies` checks Products and Eligibility; `/health/deep` includes storage and dependencies |
| Products API | Process-only | `/health/deep` checks the product catalog |
| Eligibility API | Process-only | No registered dependency checks |
| Publisher, worker and bootstrap | No HTTP health endpoint | Inspect execution, logs, database and queue state |

The internal API health endpoints are anonymous at the application layer, so
their internal network boundary matters. Deep checks can wake apps or SQL and
incur cost; they do not prove Blob upload, notification delivery or staff
sign-in. Customer checks return 503 when the operator key is not configured;
an incorrect key returns 403 when configured. Protect the key.

Staff administrators can open **Admin** in Staff Web to run the customer deep
check without handling the key and to open the existing staff deep check.
The customer result reports the HTTP outcome; a 503 can mean an unhealthy
dependency or missing customer-side key configuration. The admin page is not
a live status dashboard. For access and setup see
[Staff Web administration](components/apps/staff-web.md#administration).

In warm mode, Bicep explicitly configures liveness and readiness probes for
the HTTP apps. Cold mode does not explicitly configure these probes; Azure
platform defaults may still apply. The configured warm readiness interval is
10 seconds and liveness interval is 30 seconds. Mortgage readiness may query
SQL at that frequency while its replica runs. A SQL failure can remove a
Mortgage API replica from readiness; liveness does not query SQL. Other web
readiness checks are not end-to-end.

For safe operator-key usage and interpretation see
[customer deep checks](azure-advanced-deployment.md#monitoring-retries-and-cost).
For logs and alerts see [monitoring](LOGGING_AND_MONITORING.md). Production
needs deliberately designed readiness, restricted dependency checks,
independent synthetic journeys and owned alerts.
