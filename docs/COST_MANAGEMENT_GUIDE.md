# Cost management

There is no guaranteed monthly price or spending cap for this prototype.
Azure budgets alert; they do not stop charges. Prices depend on subscription,
region, usage, retention, tiers and current offers. Use the Azure pricing
calculator and actual Cost Management data for the target subscription.

## Main cost drivers

| Resource or activity | Cost and operational considerations |
| --- | --- |
| Container Apps | Cold mode can reduce idle replica compute; warm mode maintains web/API replicas. Requests, worker activity and image pulls still consume resources. |
| Azure SQL | Four separate databases request the free offer and serverless capacity. Eligibility has no database. Verify offer eligibility and consumption; exhaustion can make a database unavailable until the following month. Connections and maintenance can keep SQL active. |
| Networking | The environment, VNet and SQL/Blob private endpoints can incur charges even when apps are idle. |
| Registry and image builds | Basic registry storage, builds and transfers can incur charges. |
| Service Bus | Basic namespace and queue operations, retries, polling and management operations. |
| Blob and Key Vault | Storage, transactions, optional secrets and network usage. |
| Document analysis | F0 analysis allowance and quotas apply to staff-triggered classification and Layout calls; fictional classifier setup may use analysis allowance. Separate training Blob storage and transactions also cost money. |
| Logs and monitoring | Workspace ingestion and retention, optional scheduled alert, action group and optional OTLP collector/vendor costs. |
| Recovery | Backups, restored databases, storage and recovery exercises can add charges. |

See [component pages](components/README.md) for per-resource details and
[ADR-0018](adr/0018-prototype-cost-bundle-and-production-replacements.md) for
prototype trade-offs and production alternatives.

## Illustrative cold and warm estimate

The following is a **partial estimate, not a quote or spending cap**. It uses
public pay-as-you-go prices checked on 15 December 2026 for **UK South**, in
**USD before tax**, and a 30-day month. UK South is an example: the deployment
uses the resource group's region, which may be different. Subscription
agreements, currency conversion, regional prices and offers can change the
bill.

Assumptions:

- The resources remain deployed for all 30 days. Cold means the web/API
  replicas remain at zero; warm means one replica of each of the five web
  apps and APIs runs continuously and qualifies for the idle rate throughout.
  Real requests, startup, background work and readiness checks can cause active
  billing even in warm mode. Extra replicas cost more.
- The worker and publisher remain at zero and the bootstrap job does not run.
  No image builds, requests or other variable consumption are included.
- The four SQL databases qualify for the free offer and remain within its
  compute, data and backup allowances. Each database requests auto-pause on
  free-compute exhaustion, which can make it unavailable until the allowance
  resets. Eligibility and actual usage must be verified.
- The registry stays within its included 10 GB of storage. Two private
  endpoints and two private DNS zones remain deployed. Cloudflare DNS, any
  legacy Azure public DNS zone, alerts and notification provider are not included.
- The Container Apps free grant is fully available to this example and is
  shared across the subscription. Other workloads or job executions can use
  it first.

Daily values are the 30-day monthly estimate divided by 30. Container App
rows are **before** the shared free grant; the subtotal applies it once.
Values are rounded, so displayed rows may not add exactly.

| Component | Cold / day | Cold / month | Warm idle / day | Warm idle / month |
| --- | ---: | ---: | ---: | ---: |
| Customer Web (0.5 vCPU, 1 GiB) | $0.00 | $0.00 | $0.52 | $15.55 |
| Staff Web (0.5 vCPU, 1 GiB) | $0.00 | $0.00 | $0.52 | $15.55 |
| Mortgage API (0.5 vCPU, 1 GiB) | $0.00 | $0.00 | $0.52 | $15.55 |
| Products API (0.5 vCPU, 1 GiB) | $0.00 | $0.00 | $0.52 | $15.55 |
| Eligibility API (0.25 vCPU, 0.5 GiB) | $0.00 | $0.00 | $0.26 | $7.78 |
| Publisher and notification worker, scaled to zero | $0.00 | $0.00 | $0.00 | $0.00 |
| Bootstrap job, not running | $0.00 | $0.00 | $0.00 | $0.00 |
| Mortgages SQL, within assumed free allowances | $0.00 | $0.00 | $0.00 | $0.00 |
| Products SQL, within assumed free allowances | $0.00 | $0.00 | $0.00 | $0.00 |
| Customer sessions SQL, within assumed free allowances | $0.00 | $0.00 | $0.00 | $0.00 |
| Notifications SQL, within assumed free allowances | $0.00 | $0.00 | $0.00 | $0.00 |
| Basic Container Registry | $0.17 | $5.00 | $0.17 | $5.00 |
| SQL private endpoint | $0.24 | $7.20 | $0.24 | $7.20 |
| Blob private endpoint | $0.24 | $7.20 | $0.24 | $7.20 |
| SQL private DNS zone | $0.02 | $0.50 | $0.02 | $0.50 |
| Blob private DNS zone | $0.02 | $0.50 | $0.02 | $0.50 |
| **Known-cost subtotal, after Container Apps free grant** | **$0.68** | **$20.40** | **$2.94** | **$88.22** |

These are not full bills. Add costs for Service Bus operations (including
polling), Blob storage and transactions, registry builds and excess storage,
private endpoint data, DNS queries, log ingestion and retention, document
analysis beyond any allowance, network egress, optional public DNS and alerts,
and any other resources or provider charges. Cold replicas also incur compute
charges when they start or run; the table's zero assumes no runtime at all.
SQL backups or other SQL consumption outside the free offer can add charges.
The [Basic Service Bus](https://azure.microsoft.com/en-us/pricing/details/service-bus/)
operation rate used for UK South was $0.05 per million operations; actual
polling and other operations are not assumed to be zero.

For comparison, if the same five warm replicas were billed at the **active**
rate continuously, their compute would be approximately **$237.38/month** after
the full shared grant, instead of $67.82 idle. Adding the fixed registry,
endpoints and DNS assumptions gives **$257.78/month**, or **$8.59/day**,
before the additional costs above. This is a separate scenario, not a
prediction that replicas will be active all the time.

### Calculation and sources

The [Container Apps pricing page](https://azure.microsoft.com/en-us/pricing/details/container-apps/)
lists UK South consumption rates of $0.000034 per active vCPU-second and
$0.000004 per active GiB-second; the idle rates are $0.000004 for each.
For example, one 0.5-vCPU/1-GiB warm idle replica costs
`(0.5 × $0.000004 + 1 × $0.000004) × 2,592,000 seconds = $15.552`
before the grant. For all five replicas, subtract the monthly shared grant
of 180,000 vCPU-seconds and 360,000 GiB-seconds once at the applicable
rates. [Container Apps billing](https://learn.microsoft.com/en-us/azure/container-apps/billing)
explains when idle and active rates apply.

The other fixed prices are $0.1666/day for [Basic Container Registry](https://azure.microsoft.com/en-us/pricing/details/container-registry/),
$0.01/hour per [private endpoint](https://azure.microsoft.com/en-us/pricing/details/private-link/),
and $0.50/month per zone for the first 25 [Azure DNS zones](https://azure.microsoft.com/en-us/pricing/details/dns/).
See the [SQL free-offer limits](https://learn.microsoft.com/en-us/azure/azure-sql/database/free-offer-faq?view=azuresql-db)
and use the [Azure pricing calculator](https://azure.microsoft.com/en-us/pricing/calculator/)
and actual Cost Management data to replace these assumptions for your deployment.

## Manage spend

1. Before deployment, identify the subscription, region and resource group,
   estimate all resources and configure a budget notification.
2. Check Cost Management by resource and service, including resources outside
   the prototype group. Check again later for delayed charges.
3. Review SQL free-offer availability, active replicas, logging volume, alerts,
   Document Intelligence usage and optional notification provider charges.
4. When finished, follow [delete prototype resources](AZURE_PROTOTYPE_GUIDE.md#delete-when-finished)
   only after understanding that data is permanently deleted. Confirm the
   outcome and inspect retained or unrecognized resources and their costs.

For production, separately budget warm capacity, protected backups, networking,
security, telemetry, staffing and recovery. Forecasts and savings must be
validated against actual usage and approved service objectives.
