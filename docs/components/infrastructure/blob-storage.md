# Blob Storage

## Purpose

Blob Storage holds mortgage documents and ASP.NET Core Data Protection keys.
Data is separated into:

- Mortgage documents
- Customer Data Protection keys
- Staff Data Protection keys

The fictional classifier training data is held in a separate storage account
described on the [Document Intelligence operations page](document-intelligence.md);
it is not stored in the customer document account or these three containers.

## Prototype

- Private Blob endpoint
- Public network access disabled
- Separate private endpoint DNS zone
- Mortgage API managed identity for documents
- Customer and staff identities for separate key containers

## Startup and runtime

The Mortgage API validates or uses Blob document storage outside Development.
Customer and staff web apps use Blob-backed Data Protection outside Development.
Data Protection key loss can invalidate cookies and sessions.

Local Development may use file document storage. It is not transactional across
SQL audit and file writes.

## Authentication

Use separate managed identities and containers.
Do not allow customer or staff identities to reach mortgage documents.

## Upload behavior

- Validate file type and size
- Retain uncertain outcomes instead of deleting potentially committed content
- Log application and document IDs for manual reconciliation
- No durable orphan reconciliation for active applications
- No malware scanning or quarantine in prototype

## Observability and operations

There is no configured Blob capacity, access failure, orphan or recovery
alert. Inspect Mortgage API logs for the application and document IDs, then
compare SQL metadata and Blob state before removing content; wait for any
in-flight upload. Do not log document contents. Check storage access and
private DNS if identity-authorized requests fail.

Production needs owned capacity, access failure, malware and reconciliation
alerts, plus tested diagnostics and retention. Use the
[recovery guidance](../../BACKUP_AND_DISASTER_RECOVERY.md) before any restore or
deletion.

## Cost

- Blob capacity
- Transactions
- Egress
- Private endpoints
- Backup and soft-delete storage
- Logging

## Recovery

Prototype has no complete Blob recovery, immutability or malware-retention model.

Production requires:

- Recovery/soft-delete policy
- Versioning or immutability
- Malware scanning/quarantine
- Upload reconciliation
- Independent backup access
- Data lifecycle and secure deletion

