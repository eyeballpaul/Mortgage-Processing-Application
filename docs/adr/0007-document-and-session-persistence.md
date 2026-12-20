# ADR-0007: Use Blob Storage for Documents and SQL for Customer Sessions

- **Status:** Accepted
- **Recorded:** 2026-12-20
- **Relevant areas:** Data, web and security engineering

## Context

Mortgage documents are binary objects, while customer web sessions contain
small server state and require distributed availability across replicas.
Local development needs a file-based or SQL-backed substitute without exposing
Azure dependencies.

## Decision

- Store Azure mortgage documents in a private Blob container.
- Store the customer application's Data Protection keys in a separate private
  Blob container.
- Store distributed customer sessions in a separate SQL database:
  `sqldb-customer-sessions` in Azure and `customer-sessions` in local Aspire.
- Use local files for document storage in Development when Azure is unavailable.
- Keep staff Data Protection keys in a separate private Blob container in Azure.

Customer and staff key containers are separate. The staff app has no application
SQL database.

## Rationale

Blob storage is appropriate for document objects and avoids placing binary
payloads in Azure SQL. Separate containers enforce access boundaries: customer
sessions and Data Protection keys do not share mortgage document permissions.

A SQL distributed session cache supports restart and replica continuity for
customer state. It allows a server-generated actor and submission receipt to
survive individual web replicas.

## Consequences

### Positive

- Documents scale separately from relational application data.
- Private endpoint access can be combined with managed identity authorization.
- Sessions survive a web replica restart or scale event.
- Local file storage makes the standalone development experience possible.

### Negative

- Document SQL metadata and Blob uploads can produce partial outcomes.
- Blob cleanup and orphan reconciliation require careful compensating behavior.
- Session SQL introduces latency and a customer-session database dependency.
- The prototype lacks malware scanning, durable upload reconciliation and
  complete Blob recovery testing.

## Safety behavior

When upload or SQL commit outcome is uncertain, uploaded content is retained
rather than deleting it and risking loss of a committed document. Known
pre-commit failures and concurrency conflicts are compensated immediately.
The API records application and document IDs for investigation.

Local file storage is used only for document bytes in development; application
state, audit entries and outbox rows are always held in SQL or, for tests and
the standalone API, in memory.

## Alternatives considered

### Store documents in SQL

Rejected for this prototype because Blob storage is a more natural binary
object store and can be accessed through private networking.

### Share document and key containers

Rejected because a key or document principal would gain unnecessary access
across data categories.

### In-memory customer sessions

Rejected for distributed replicas because sessions would disappear on restart
and could prevent submission recovery.

