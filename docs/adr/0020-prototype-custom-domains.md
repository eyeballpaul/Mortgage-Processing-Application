# ADR-0020: Manage Prototype Public DNS in Cloudflare with Managed Certificates

- **Status:** Accepted
- **Recorded:** 2026-12-20
- **Relevant areas:** Azure platform, deployment, security and operations

## Context

The two prototype web apps need stable, understandable HTTPS hostnames even
when the Container Apps environment is destroyed and recreated. The parent
domain is served by Cloudflare nameservers and is used for other purposes, so
the prototype must not take over its DNS or require a separate billable zone.
The project uses a retained resource group and guarded, cost-conscious
create/delete workflows.

## Decision

Manage the prototype's `apply` and `staff` CNAMEs and their `asuid` TXT
verification records in the parent Cloudflare zone. Keep CNAMEs DNS-only so
they point directly to the generated Container App hostnames, and use Azure
Container Apps managed certificates. Create and Deploy reconcile these records
and bindings; Delete removes owned prototype records and callbacks but leaves
the parent zone and unrelated records intact. Generated hostnames remain
available, and the staff custom-domain OIDC callbacks are registered without
removing other registration settings.

Use a parent-zone DNS Edit token stored as a GitHub repository secret.
Automation checks exact names, ownership comments and current values, and
stops on conflicts instead of adopting records. Deployment workflows serialize
with each other. Record checks and subsequent mutations are not atomic against
external writers; avoid concurrent manual DNS changes.

## Consequences

- The prototype hostnames survive app recreation without a separate billable
  Azure public DNS zone. The parent Cloudflare zone and any applicable provider
  or domain-registration costs remain.
- The token can edit DNS across the parent zone, even though the automation
  limits its own operations to four names. Workflow access and the token must
  be protected.
- Public DNS, CAA, certificate issuance and renewal remain operational
  dependencies. DNS propagation and negative caching can delay deployment.
- Record creation and cleanup, managed certificates and staff sign-in on the
  custom names require live verification. Cold scale-to-zero behavior during
  certificate renewal is unverified.
- Custom names do not add a WAF, private origin, stronger staff access
  controls or production availability. The
  [runbook](../components/infrastructure/public-dns.md) describes the
  operational prerequisites and production work.

## Alternatives

- **Delegate a prototype subdomain to an Azure public DNS zone:** isolates the
  prototype's records but adds a retained, billed zone and a one-time registrar
  delegation.
- **Edit parent DNS manually:** avoids an API token in GitHub but makes
  repeated deployment and cleanup error-prone and leaves dangling records.
- **Use generated Azure hostnames:** cheaper and simpler, but not stable across
  environment recreation or as easy to communicate.
- **Move the whole parent zone to Azure:** unnecessary for the prototype and
  risks affecting unrelated uses of the domain.
- **Use a production edge and purchased certificates:** more control, but
  extra cost and operational complexity outside the fictional-data prototype.
