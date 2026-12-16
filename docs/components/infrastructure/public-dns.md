# Public DNS and managed certificates

## Purpose and status

The optional custom domains use records in the parent Cloudflare zone, not a
delegated Azure public DNS zone. The Container Apps use `apply.<prototype
subdomain>` and `staff.<prototype subdomain>`; their generated Azure hostnames
remain available and the APIs stay internal. On 2026-12-16, the Cloudflare
zone, credentials and public delegation passed the live setup check, and the
empty legacy Azure public zone was deleted. Cloudflare record creation and
cleanup, managed certificates and staff sign-in have mock tests where applicable
but have **not yet been verified live**.

## One-time setup

1. Make Cloudflare authoritative for the parent domain. Remove any child NS
   delegation or DS record for the prototype subdomain after checking DNSSEC;
   conflicting CNAME or DNAME records on the subdomain also block setup.
   Preserve unrelated records.
2. Set repository variable `PROTOTYPE_DNS_ZONE` to the lowercase prototype
   subdomain, for example `mortgageprototype.pdsoftware.uk`, and
   `CLOUDFLARE_ZONE_ID` to the parent Cloudflare zone ID.
3. Store a Cloudflare API token as repository secret `CLOUDFLARE_API_TOKEN`.
   Scope it to the parent zone with DNS Edit permission. The token can edit
   DNS throughout that zone, even though these scripts restrict their own
   changes to the four prototype names. Protect the secret and restrict who can
   modify or run deployment workflows. Create, Deploy and Delete require the
   token and zone ID whenever `PROTOTYPE_DNS_ZONE` is configured.
4. Commit and push the workflows to `main`, let CI pass, then run **Prepare
   prototype DNS zone**. It checks the Azure subscription and group, the
   Cloudflare zone and credentials, public nameservers, child delegation and
   conflicts. It does not create an Azure DNS zone.
5. Run Create if the prototype is absent, or Deploy for an existing prototype.
   The workflow creates DNS-only CNAMEs and Azure
   verification TXT records, waits for public DNS propagation, requests
   managed certificates, checks HTTPS readiness and configures staff sign-in.
   Negative DNS caching can delay propagation; inspect the logs and retry if
   the wait times out.

Managed certificates require public HTTP ingress accessible to DigiCert, a
direct CNAME to the generated app hostname, and any applicable CAA policy to
permit DigiCert. The app must be running during issuance and renewal. Whether
scale-to-zero satisfies those requirements is not verified; use warm mode if
necessary and test renewal. See Microsoft's [managed certificate
requirements](https://learn.microsoft.com/azure/container-apps/custom-domains-managed-certificates).

## Reconciliation, deletion and recovery

Create and Deploy manage only `apply`, `staff`, `asuid.apply` and
`asuid.staff` under `PROTOTYPE_DNS_ZONE`. CNAMEs are DNS-only, not proxied.
Records are created if absent and changed or deleted only when their type,
ownership comment, value and other checks match. Unexpected or modified
records at these names stop the operation; unrelated parent-zone records are
not managed. Inspect and resolve conflicts deliberately rather than removing
ownership comments to force an operation.

New ownership comments use a SHA-256 digest of the record value to stay within
Cloudflare's 100-character Free plan limit. Existing value-based ownership
comments remain supported. Cloudflare API failures report numeric error codes
when available, without printing the provider's error messages.

The scripts re-read records immediately before updates or deletes, but
Cloudflare conditional update/delete guarantees have not been established.
These checks are **not atomic** against a concurrent manual or external
writer. Avoid simultaneous DNS edits. Deployment workflows serialize with each
other, but cannot serialize external changes. A failure can leave partial
changes: inspect the workflow log and DNS records before retrying.

Delete checks Cloudflare records before removing staff callbacks, then removes
owned prototype records and Azure resources. It leaves the Cloudflare zone and
unrelated records intact. If the staff app is missing, known callbacks block
deletion; older generated-host callbacks might not be discoverable and must be
reviewed manually.

### Retiring the legacy Azure zone

Normal Delete retains any correctly tagged, empty legacy Azure public DNS
zone; it stops if that zone contains records other than its default NS and SOA.
The zone remains billable until explicitly deleted. After the new workflows
are pushed and Cloudflare setup has succeeded, verify the subscription,
resource group, zone identity, ownership tags, zone contents, public
nameservers and absence of an active deployment. Remove the old Azure zone
only when it is no longer delegated and no workflow depends on it. Do not
delete Azure's private DNS zones.

## Operations, security and cost

- DNS is global; apps retain their cold/warm scaling and may have cold starts.
- Custom domains do not add a WAF, private origin, MFA policy or monitoring.
  Add independent availability and certificate-renewal monitoring before
  relying on the service.
- Cloudflare plan, domain registration and Azure services may incur charges.
  Container Apps managed certificates currently have no separate certificate
  charge, subject to provider requirements. Check current provider pricing.
- Production requires an approved domain, DNSSEC/CAA and renewal policy,
  controlled recovery, a suitable security edge and a tested certificate
  lifecycle. This prototype is intended for fictional data.
