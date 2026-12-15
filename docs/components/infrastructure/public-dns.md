# Public DNS and managed certificates

## Purpose and status

An optional persistent Azure DNS zone delegates only the prototype subdomain;
the registrar continues to host the parent domain. The two public Container
Apps use `apply.<zone>` and `staff.<zone>`. Generated Azure hostnames remain
available. APIs stay internal. This automation is mock-tested, **not yet
validated against live Azure, DNS, certificates or staff sign-in**.

Certificates use explicit, randomly generated names instead of the Azure CLI
2.93.0 automatic binding path, which checks the wrong name for availability.
Creation is not conditional, so a concurrent external creation with the same
80-bit random name remains a theoretical race. The certificate lifecycle still
requires live validation. Explicit certificate creation and managed-only
listing use Azure CLI preview commands. Existing unrelated certificates for
the same hostname cause the workflow to stop rather than adopt them.

## One-time setup

Commit and push these workflows to `main` and let CI complete before using
them. An administrator must have the existing GitHub deployment identity and
group-scoped Contributor permissions. Creating the zone is billable.

1. Set the GitHub repository variable `PROTOTYPE_DNS_ZONE` to the lower-case
   subdomain, for example `mortgageprototype.pdsoftware.uk`. Do not set it to
   a hostname such as `staff...`. Until setup succeeds, creation and deletion
   workflows stop because the configured zone does not exist.
2. Run **Prepare prototype DNS zone** from `main`. It verifies the configured
   subscription and resource group, checks parent authoritative servers for an
   existing delegation, creates a new zone without overwriting an existing one,
   and prints Azure's assigned nameservers. A same-named existing zone is
   accepted only with the expected prototype ownership tags.
3. In the parent domain's DNS at the registrar, add NS records for the
   `mortgageprototype` subdomain using **all** nameservers printed in the
   workflow. Do not replace the parent domain's nameservers or its other DNS
   records. If DNSSEC or DS records are in use, arrange a valid delegation with
   the DNS administrator; a mismatched DS record can break resolution.
4. Wait for propagation. Check `dig +short NS mortgageprototype.pdsoftware.uk`
   and compare all answers with the workflow output. Then run the cold or warm
   create workflow. It checks delegation, deploys the apps, creates direct
   CNAME and `asuid` TXT validation records, requests managed certificates,
   verifies TLS and readiness, and adds the staff custom-domain OIDC callbacks.
   The workflow summary lists both custom URLs.

The managed certificate requires public HTTP ingress accessible to DigiCert,
a direct CNAME to the app's generated domain, and any applicable CAA policy to
permit DigiCert. The app must be running during issuance and renewal. Whether
scale-to-zero satisfies those requirements in this deployment is not yet
verified; use warm mode if necessary and test renewal. See
[Microsoft's managed certificate requirements](https://learn.microsoft.com/azure/container-apps/custom-domains-managed-certificates).

## Reconciliation, deletion and recovery

Create and deploy-changes workflows reconcile configured custom domains. Web
app infrastructure deployments carry forward existing TLS bindings. Records
are created only if absent, or updated only when the ownership metadata and
current value match; conditional ETags protect against concurrent updates.
Unexpected zone records or conflicting ownership stop automation rather than
being adopted or overwritten.

Delete validates the zone and its records, removes the current staff generated
and custom callbacks, removes owned app records, and then removes apps and the
environment (including its managed certificates). It retains the public DNS
zone and parent delegation so a later create can repopulate the records. The
workflow refuses unknown, modified or extra zone records, including additional
CAA records placed directly in this dedicated zone. Manage any necessary CAA
policy in the appropriate parent DNS zone after checking inheritance.
Inspect and resolve a conflict deliberately; do not strip ownership tags to
force deletion. The scripts can stop after partial changes; inspect the log and
retry. If the zone is missing while configured, delete stops.
If the staff app is already missing, delete cannot establish its registration
ownership: it stops if known callbacks remain. Inspect and remove obsolete
generated-host callbacks manually before retrying; older hostnames may no longer
be discoverable from DNS.

Do not delete the zone or resource group as part of normal teardown. Deleting
the zone loses its allocated nameservers; recreating a same-named zone may
allocate different ones and break the parent delegation. The setup workflow
refuses to create a replacement while the parent is still delegated. For
permanent retirement, remove app records and callbacks, remove the parent NS
delegation, then deliberately remove the zone and the GitHub variable. Inspect
the remaining resources and charges.

## Operations, security and cost

- DNS is global and has no cold or warm replica setting; web apps retain their
  existing cold/warm scaling and can have cold-start delays.
- Staff sign-in remains protected by Entra; custom names do not add a WAF,
  private origin, MFA policy or production-grade edge. Customer sessions and
  backend managed identities are unchanged.
- Workflow output records failures and checks HTTPS readiness during
  provisioning. There is no independent DNS, certificate-expiry, renewal,
  external availability or alerting monitor; add these before relying on it.
- Azure DNS charges for the retained zone and queries; domain registration and
  other Azure services also have costs. Container Apps managed certificates
  are currently provided without a separate certificate charge, subject to
  provider requirements. Check current
  [Azure DNS pricing](https://azure.microsoft.com/pricing/details/dns/) and
  [managed-certificate documentation](https://learn.microsoft.com/azure/container-apps/custom-domains-managed-certificates).
- Production needs approved domain ownership, DNSSEC/CAA and renewal policy,
  independent monitoring and alerting, an appropriate WAF and access edge,
  controlled recovery, and a tested certificate lifecycle. This prototype
  remains intended for fictional data.
