# ADR-0020: Delegate a Prototype DNS Subdomain

- **Status:** Superseded for DNS hosting by Cloudflare; see the [current runbook](../components/infrastructure/public-dns.md).
- **Recorded:** 2026-12-15
- **Relevant areas:** Azure platform, deployment, security and operations

## Context

This ADR records the original Azure DNS decision. The current implementation
uses the parent Cloudflare zone instead of delegating a public Azure DNS zone.

The two prototype web apps need stable, understandable HTTPS hostnames even
when the Container Apps environment is destroyed and recreated. The parent
domain may be used for other purposes, so the prototype must not take over its
DNS. The project already uses a retained resource group and guarded,
cost-conscious create/delete workflows.

## Decision

Delegate a dedicated prototype subdomain from the parent DNS provider to a
persistent Azure DNS public zone in the retained prototype resource group.
Use `apply` and `staff` CNAMEs directly to the respective generated Container
App hostnames, plus the required `asuid` TXT verification records. Request
Container Apps managed certificates. Keep generated hostnames available and
register the staff custom-domain OIDC callbacks without removing other
registration settings.

The setup workflow creates or verifies the zone; the registrar delegation is a
one-time manual action. Create and reconciliation manage the app records and
bindings. Normal delete removes owned app records and callbacks before
removing the apps, while retaining the zone and delegation. It refuses
unrecognized or changed records. Web app template updates preserve existing
bindings.

## Consequences

The hostnames can survive app recreation without moving the whole parent
domain, and the managed certificates avoid a separate certificate purchase.
The DNS zone and queries incur ongoing charges after prototype deletion.
Delegation, DNSSEC and CAA settings require operator care; loss of the zone can
change its nameservers and require a parent DNS update. Certificate issuance
and renewal depend on the provider's public validation requirements and must
be monitored. Cold scale-to-zero behavior during renewal remains unverified.

The path has mock tests but has not been validated live. Custom names do not
add a WAF, private origin, stronger staff access controls, or production
availability. The [runbook](../components/infrastructure/public-dns.md)
describes the operational prerequisites and production work.

## Alternatives

- **Use generated Azure hostnames:** cheaper and simpler, but not stable across
  environment recreation or as easy to communicate.
- **Manage each record manually at the registrar:** avoids a separate Azure
  DNS zone but makes repeated create/delete error-prone and leaves dangling
  records unless manually cleaned up.
- **Move the whole parent zone to Azure:** unnecessary for the prototype and
  risks affecting unrelated uses of the domain.
- **Use a production edge and purchased certificates now:** more control, but
  extra cost and operational complexity outside the fictional-data prototype.
