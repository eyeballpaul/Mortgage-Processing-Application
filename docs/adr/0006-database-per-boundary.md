# ADR-0006: Use Database Resources Owned by Separate Boundaries

- **Status:** Documented prototype choice
- **Recorded:** 2026-12-13
- **Relevant areas:** Data and application engineering

## Context

The system stores four distinct categories of data: mortgage applications and
audit records, product catalog data, customer distributed sessions and
notification processing state. Combining these categories in one schema could
allow one runtime identity or migration to affect unrelated features.

## Decision

Use separate Azure SQL databases, with separate EF Core migration histories:

| Logical database | Owner |
| --- | --- |
| `mortgages` | Mortgage applications, audit history, tombstones and outbox |
| `products` | Product catalog and seed data |
| `customer-sessions` | Distributed customer session cache |
| `notifications` | Worker notification deduplication and email delivery state |

Azure uses the corresponding names `sqldb-mortgages`, `sqldb-products`,
`sqldb-customer-sessions` and `sqldb-notifications`. The local Aspire environment
uses the logical names above for separate databases in one SQL container.
The database-bootstrap job applies migrations and provisioned
data roles in Azure. Runtime identities do not receive schema-migration
administration rights.

## Rationale

Separate migration histories make ownership and release changes clearer. They
also let the staff app remain database-free, keep the customer session cache
independent from mortgage data and isolate notification retries and provider
delivery state from the mortgage transaction.

One SQL logical server and, locally, one SQL container are used to reduce
prototype infrastructure and setup cost. Logical separation does not imply
that one database resource is appropriate for production capacity or recovery.

## Consequences

### Positive

- Independent schemas, migration histories and data roles.
- Clearer recovery and restore boundaries.
- Session state and notification state cannot accidentally become mortgage tables.
- Azure bootstrap can provision one migration identity and separate runtime users.

### Negative

- Cross-database transactions are not available.
- Deployment must coordinate migrations and application compatibility.
- Additional databases can increase cost and operational work.
- Existing data created under an older migration history cannot be reset without
  a migration plan.

## Alternatives considered

### One shared SQL database

This would simplify connection and backup management but blur ownership and
allow application migrations or broad roles to affect unrelated areas.

### One database server per service

This would strengthen isolation but increase Azure cost and setup complexity
for the prototype.

### NoSQL or independent database products

NoSQL would not align with the repository's transactional requirements,
EF Core implementation and the need to demonstrate SQL-backed submission
consistency.

## Invariants

- A runtime application must receive only the data roles it needs.
- A database migration is owned by the migration project for that database.
- Cross-database consistency is established through application workflows,
  outbox records or documented manual recovery, not distributed transactions.

