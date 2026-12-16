# Backup and recovery

**The prototype does not have a complete, verified disaster recovery
solution.** No RTO, RPO, regional failover, backup retention or restore time is
promised. Use fictional data only and verify the actual Azure settings rather
than assuming a backup exists.

## What needs recovery

| Asset | Prototype considerations |
| --- | --- |
| Four Azure SQL databases | Independent `sqldb-mortgages`, `sqldb-products`, `sqldb-customer-sessions` and `sqldb-notifications` histories and restore points. The template requests local backup redundancy; confirm actual retention and restore availability. |
| Document blobs | SQL restoration alone does not recover document content. Blob versioning, soft delete and isolated recovery must be separately assessed and tested. |
| Data Protection keys | Lost keys can invalidate cookies and sessions. Customer and staff keys are in separate Blob containers. |
| Service Bus queues and outbox | SQL and queues are not restored atomically. Reconcile pending, published and dead-lettered events to avoid loss or duplicates. |
| Images, configuration and secrets | Preserve known compatible image digests, infrastructure, Entra configuration, identities and securely held secret values. Never store credentials in Git. |

Deleting prototype resources permanently removes the SQL, Blob, queue, image
and log data covered by the workflow. Read its precise scope and retained
resources before using it. A budget does not prevent charges after a failure.

## Practice before relying on recovery

The [isolated SQL restore exercise](../README.md#restore-exercise) describes
restoring a new database with fictional data, verifying it and carefully
cleaning up the exercise resource. It has not been executed in Azure as part
of this documentation update. A restore may incur charges.

Before any real recovery, determine a safe restore point and permissions;
preserve the original, restore to a separate destination, verify data and
schema, and design a coordinated cutover for apps, identities, documents,
sessions and queues. Do not copy generic extraction scripts or assume the
application has a read-only switch. Validate the complete journey and avoid
blind notification replay.

Production requires approved RTO/RPO, retention, redundancy, isolated
recovery copies, security controls, tested regional and component recovery,
repeatable cutover and evidence of exercises. See the
[productionisation roadmap](production-readiness-roadmap.md).
