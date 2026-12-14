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
