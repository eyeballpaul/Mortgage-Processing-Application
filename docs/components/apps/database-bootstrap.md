# Database Bootstrap Job

## Purpose

The Database Bootstrap Container Apps job applies four SQL migration histories,
creates managed-database principals and grants runtime identities the minimum
required SQL roles.

- Azure job: `job-pd-mortgage-db-bootstrap`
- Project: `PD.Mortgages.DatabaseBootstrap`

## Startup

1. Obtain SQL admin token with the bootstrap managed identity.
2. Ensure each runtime managed identity exists in its database.
3. Grant reader/writer data roles according to each component.
4. Apply migrations for all four databases (each has a single `InitialCreate`
   migration; the notifications migrations live in `PD.Notifications.Persistence`).
5. Grant only `SELECT` and `UPDATE` on `dbo.MortgageOutbox` to the outbox publisher.

The job does not copy data between databases.

The Container Apps job has a manual trigger, a 30-minute timeout and no job
retries. Creation and release workflows can invoke it when needed; it is not
scheduled.

## Deployment

- No ingress
- Manual trigger only
- Consumption workload profile
- 0.5 CPU and 1 GiB prototype allocation
- Pull identity and bootstrap identity only
- Schema changes to a database that already holds data require migration planning

## Authentication

The bootstrap identity is the temporary SQL administration identity.
Runtime identities do not receive migration or schema-administration privileges.

## Authorization

- Mortgages: reader/writer
- Products: reader
- Customer sessions: reader/writer
- Notifications: reader/writer
- Outbox publisher: table-specific `SELECT` and `UPDATE`

## Observability

- Console job logs
- Migration and identity principal errors
- Job execution status and timeout

Production requires release evidence, approval and retained migration outcomes.
No dedicated failure alert is configured. Inspect the job execution and
console logs after each invocation; investigate principal, network or
migration errors before retrying.

## Cost

- Job compute only while running
- SQL free or production capacity
- Container image pull
- Migration logs

## Recovery

- Failures have no automatic retry
- Inspect the partial state before rerunning
- Re-running bootstrap is expected to be idempotent for principals and migrations
- Migration compatibility must be checked before a release

## Known gaps

- No automatic scheduled execution
- No approval or formal release evidence in the prototype
- No schema drift alert
- No backup-aware migration policy

## Production and operator procedure

Review the migration plan, compatible image digest and restore strategy before
running. Follow the [bootstrap release steps](../../AZURE_PROTOTYPE_GUIDE.md#release-changes-to-an-existing-prototype);
check execution status and all four migration histories. A failure can leave
partial changes. Do not retry or roll back an image until schema compatibility
and partial state are understood. Production needs owned job-failure alerts,
approval, migration evidence and tested recovery.

