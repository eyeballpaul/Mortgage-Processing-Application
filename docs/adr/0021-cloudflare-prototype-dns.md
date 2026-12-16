# ADR-0021: Manage Prototype Public DNS in Cloudflare

- **Status:** Documented prototype choice
- **Recorded:** 2026-12-16
- **Relevant areas:** DNS, deployment, security and operations
- **Supersedes:** [ADR-0020](0020-prototype-custom-domains.md) for DNS hosting

## Context

The prototype needs stable public names across Container Apps recreation.
ADR-0020 used a dedicated Azure public DNS zone, retained and billed after
prototype deletion. The parent domain now uses Cloudflare nameservers, and
the owner requested automated Cloudflare DNS changes rather than retaining
the Azure public zone.

## Decision

Manage the prototype's `apply` and `staff` CNAMEs and their `asuid` TXT
verification records in the parent Cloudflare zone. Keep CNAMEs DNS-only so
they point directly to the generated Container App hostnames, and continue
using Azure Container Apps managed certificates. Create and Deploy reconcile
these records and bindings; Delete removes owned prototype records and
callbacks but leaves the parent zone and unrelated records intact.

Use a parent-zone DNS Edit token stored as a GitHub repository secret.
Automation checks exact names, ownership comments and current values, and
stops on conflicts instead of adopting records. Deployment workflows serialize
with each other. Record checks and subsequent mutations are not atomic against
external writers; avoid concurrent manual DNS changes.

## Consequences

- The existing prototype hostnames can be retained without a separate
  billable Azure public DNS zone. The parent Cloudflare zone and any applicable
  provider or domain-registration costs remain.
- The token can edit DNS across the parent zone, even though the automation
  limits its own operations to four names. Workflow access and the token must
  be protected.
- Public DNS, CAA, certificate issuance and renewal remain operational
  dependencies. DNS propagation and negative caching can delay deployment.
- The Cloudflare zone and public delegation passed the live setup check on
  2026-12-16, and the empty legacy Azure public zone was deleted. Record
  creation and cleanup, managed certificates and staff sign-in have not yet
  been verified live.

## Alternatives

- **Retain the Azure DNS subzone:** keeps the earlier isolation model but
  continues the separate Azure zone cost and requires child delegation.
- **Edit parent DNS manually:** avoids an API token in GitHub but makes
  repeated deployment and cleanup more error-prone.
- **Use generated Azure hostnames:** avoids custom DNS automation but loses
  stable, human-readable names across recreation.

The [public DNS runbook](../components/infrastructure/public-dns.md) covers
setup, security, conflict handling and recovery.
