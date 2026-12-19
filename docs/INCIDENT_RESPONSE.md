# Prototype incident response

There is no established production on-call service or guaranteed response
time. For an issue with the demo, contact the person operating the deployment
through an agreed private channel. Never share credentials, tokens or real
customer data.

1. Record the affected app, UTC time, symptoms and relevant workflow or
   revision. Stop changes that could make the situation worse.
2. Inspect the failed workflow and its first error. A failed deployment can
   leave partial changes and billable resources.
3. Check app revisions, logs and the appropriate
   [health endpoint](HEALTH_CHECKS.md). Scale-to-zero or SQL resume can delay
   the first request; do not assume a particular duration.
4. For a submission with an uncertain outcome, check its status and receipt
   before retrying. For document uncertainty, inspect application metadata and
   logs before removing any blob.
5. For notification failures, inspect the SQL outbox, wake-up queue,
   notification queue, dead letters and worker logs before controlled replay.
   Inspect the hourly recovery job's execution history; outages or failed jobs
   can leave rows pending. See [notification recovery](azure-advanced-deployment.md#monitoring-retries-and-cost).
6. If data recovery is necessary, stop and follow
   [backup and recovery](BACKUP_AND_DISASTER_RECOVERY.md). Do not assume an
   image rollback restores database state. There is no automated whole-system
   rollback; see [CI/CD](CI_CD_PIPELINES.md#mode-changes-and-rollback) for the
   limited individual-image option.
7. Check remaining Azure resources and costs after resolving or abandoning the
   deployment. Record cause, changes and follow-up work.

For real use, define severity levels, named responders, escalation, customer
communications, recovery authority and incident exercises before launch.
