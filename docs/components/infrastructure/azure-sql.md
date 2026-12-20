# Azure SQL

## Purpose

Azure SQL provides transactional mortgage and supporting data. Each database
has an independent EF Core migration history.

| Database | Owner | Runtime access |
| --- | --- | --- |
| `sqldb-mortgages` | Mortgage API | Reader/writer |
| `sqldb-products` | Products API | Reader |
| `sqldb-customer-sessions` | Customer Web | Reader/writer |
| `sqldb-notifications` | Notifications Worker | Reader/writer |

The outbox publisher receives table-specific `SELECT` and `UPDATE` on `sqldb-mortgages`,
not general mortgage writer access.

## Prototype

- One logical SQL server
- Four separate databases
- Private endpoint and private DNS zone
- Public network access disabled
- Free SQL offer requested
- Serverless/low cost compute
- 32 GiB maximum size
- Local backup redundancy
- `AutoPause` on free allowance exhaustion
- Bootstrap job applies migrations

### Start and wake behavior

Apps connect through managed identity.
SQL can auto-pause after inactivity and can take additional time to resume.
Maintenance, connections and deep checks may keep SQL active.
When free allowance is exhausted, SQL can remain unavailable until the next
month.

## Authentication

- Bootstrap identity is the migration and principal administration identity
- Runtime identities are external SQL users mapped to managed identity client IDs
- Mortgage, Products, customer sessions and notification identities are separate
- `TrustServerCertificate=False` and Encrypt=true are required

## Migration

The database-bootstrap job applies migrations in database release order.
Future changes use expand-and-contract:

1. Add compatible schema
2. Deploy compatible application
3. Validate
4. Remove fields only after every revision that reads them is retired

## Health

Mortgage API readiness queries its repository, including SQL when SQL-backed;
warm-mode Bicep configures that readiness probe every 10 seconds. Its liveness
does not query SQL. Other web/API readiness checks do not prove SQL health.
Customer deep checks require an operator key, staff deep checks require staff
authentication, and internal API deep endpoints rely on internal ingress.
Frequent SQL checks can affect readiness, wake-up and cost; assess probe design
against measured production requirements.

## Monitoring

Prototype gaps include no complete SQL capacity, wait, deadlock, exhaustion,
backup or restore dashboards.
No dedicated SQL alert is configured. Investigate connection failures using the
app and bootstrap logs, SQL free allowance, managed-identity permissions,
private endpoint and DNS before retrying.

Production alerts should cover:

- Connection failures
- DTU/vCore utilization
- Storage use
- Waits and deadlocks
- Replica or resume failures
- Free or paid spending limits
- Backup failure
- Restore and RPO drift
- Long-running migration operations

## Cost

- Free offer usage and exhaustion
- Compute capacity
- Storage
- Private endpoints
- Backup storage
- Outbound and logging cost
- Active connections and maintenance

The £20 budget or Azure budget is not a spending guarantee or cap.

## Recovery

Prototype backup and restore are not a complete production recovery solution.
There is no verified regional failover or measured RTO/RPO.

Production requires:

- SQL point-in-time retention
- Long-term protected backups
- Regional design
- Restore and failover exercises
- Backup isolation from production compromise
- Tested application and queue behavior after SQL recovery

## Known gaps

- Free allowance can make databases unavailable
- AutoPause and resume behavior are unvalidated in the full Azure journey
- Local backup redundancy
- No complete single-region and SQL failover exercise
- Migration compatibility is not a substitute for a rollback plan

