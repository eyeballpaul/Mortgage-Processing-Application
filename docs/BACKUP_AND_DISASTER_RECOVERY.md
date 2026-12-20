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

The [isolated SQL restore exercise](#isolated-sql-restore-exercise) describes
restoring a new database with fictional data, verifying it and carefully
cleaning up the exercise resource. It has not been executed in Azure. A restore
may incur charges.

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

## Isolated SQL restore exercise

Practice with fictional data in a separate exercise resource group before
relying on recovery. Azure SQL point-in-time restore creates a **new** database
and may incur charges.

1. In Azure Portal, select the exercise subscription and resource group, then
   open the exercise mortgage SQL database. The prototype template names its
   database `sqldb-mortgages`; verify the actual source name. Check the
   available restore window and expected cost.
2. Choose a UTC recovery time and a unique destination database name. In a
   terminal signed in to the same subscription, replace the placeholders and
   run:

   ```bash
   az sql db restore --resource-group "<exercise-resource-group>" --server "<sql-server>" \
     --name "<exercise-source-database>" --dest-name "<exercise-restore-database>" --time "<UTC-time>"
   ```

3. Use an authorized SQL client to check the restored migration history,
   application and audit counts, and a fictional submitted application's data.
4. In an isolated environment, run a compatible API revision with appropriate
   identity permissions and verify a staff read. Do not point the running apps
   at the exercise database or overwrite the original.
5. Record the recovery point, elapsed time and results. When finished, verify
   the exercise database name and delete **only** that database.

SQL restore does not restore document blobs or Data Protection keys.
Independently plan, configure and test Blob backup/version recovery before
storing any important files; this template does not enable a complete Blob
recovery solution. Products, customer sessions and notifications have
independent databases and restore points; restoring one does not make the
others transactionally consistent. Lost sessions or keys prevent customers
recovering their prior anonymous session. A real recovery requires a
coordinated cutover plan and validation, not just this exercise. This procedure
has not yet been executed in Azure.
