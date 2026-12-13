# ADR-0012: Use Independent EF Core Histories and Expand-and-Contract Releases

- **Status:** Documented prototype choice
- **Recorded:** 2026-12-13
- **Relevant areas:** Data and delivery engineering

## Context

The system has separate SQL databases and can deploy application images
independently. A migration coupled to all databases or run by every runtime
could grant excessive privileges and could make old application revisions
incompatible with a changed schema.

## Decision

- Each database has a separate EF Core migration project and history.
- Aspire services apply their own migrations for local development.
- Azure uses a dedicated database-bootstrap job for migration administration
  and data-role provisioning.
- Runtime identities do not receive schema administration roles.
- Planned deployments run migration/bootstrap work before application image
  reconciliation when bootstrap inputs or baseline state require it.
- Future database changes use expand-and-contract migrations:
  1. deploy a schema compatible with current and new revisions;
  2. deploy and validate the new application;
  3. remove obsolete columns or constraints only after old revisions are retired.

## Rationale

Independent migration histories make database ownership explicit and avoid
coupling unrelated schemas. A bootstrap identity also separates privileged
schema changes from every application runtime.

Expand-and-contract preserves compatibility for a period and makes rollback
safer. A migration is not treated as a rollback mechanism; old revisions and
their JSON contracts must be checked before a schema change is reversed.

## Consequences

### Positive

- Runtime identities cannot apply or revert schema migrations.
- Database changes can be mapped to their owning migration project.
- Deployments can coordinate schema and app compatibility.
- Retired schemas can be removed after old revisions are no longer in use.

### Negative

- Bootstrap state and migration baselines require explicit reconciliation.
- Existing databases with older migration histories need a data-safe migration
  or a disposable reset.
- Expand-and-contract changes can retain obsolete columns temporarily.
- An incompatible migration can make image rollback unsafe.

## Alternatives considered

### Runtime migration startup

Rejected for Azure because it grants runtime identities migration privileges
and makes concurrent replicas race to migrate.

### One shared migration history

Rejected because it would imply cross-database ownership and would make
rollback or isolated restore harder.

### Direct schema deletion during deploy

Rejected because old app revisions and in-flight requests can depend on the
existing schema.

