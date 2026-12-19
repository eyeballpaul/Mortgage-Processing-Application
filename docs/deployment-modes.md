# Cold and warm deployment modes

The Bicep application modules support `deploymentMode` values `cold` and
`warm`. This is a prototype capacity choice, not a service-level guarantee.

| Setting | Cold | Warm |
| --- | --- | --- |
| Web/API minimum replicas | 0 | 1 |
| Web maximum | 1 | 2 |
| API maximum | 2 | 3 |
| Explicit Bicep liveness/readiness probes | Not configured | Configured |
| Expected trade-off | Lower idle app compute; cold-start delay | Continuous app compute; fewer app cold starts |

In the customer and staff web apps, same-tab links and form submissions show a
waiting notice if the next page takes more than 2.5 seconds to load. This indicates
a slow response, not necessarily a cold start. A direct first visit cannot show
the notice until the app has returned its page.

Azure may apply platform defaults when explicit probes are absent. Mortgage
API readiness checks its repository, including SQL when SQL-backed; other
web/API readiness checks do not prove their dependencies are available. See
[health checks](HEALTH_CHECKS.md).

Warm apps do not guarantee warm SQL, zero latency, availability or a complete
customer journey. Cold-start and SQL-resume times have not been established by
representative measurements. Queue-driven workers and the manually triggered
bootstrap job have separate scaling settings. SQL free allowance exhaustion
can make a database unavailable independently of app mode.

## Choose a mode when creating

1. Complete [one-time setup](azure-on-demand-setup.md), then open the
   repository in GitHub and select **Actions**.
2. Select **Create prototype - cold** or **Create prototype - warm**.
   Select **Run workflow**, choose `main`, and select **Run workflow** again.
3. Check the run's logs and wait for success. In Azure
   Portal, inspect **Scale** on each of the two web apps and three APIs:
   minimum replicas should be 0 for cold or 1 for warm. Verify app health and
   the fictional-data customer journey as described in the
   [lifecycle guide](AZURE_PROTOTYPE_GUIDE.md#run-the-workflows).

Creation records the selected mode in the resource group's
`pd-deployment-mode` tag before deploying apps. **Deploy prototype changes**
reads that tag and preserves the mode, including when it recreates a missing
app. It stops before deployment if the tag is missing or invalid, or existing
web/API minimum or maximum replica settings disagree with the saved mode.
It can also apply other pending changes, including migrations and deletions;
review those before running it. Selective image releases do not change mode.
An earlier GitHub repository variable named `DEPLOYMENT_MODE`, if present,
is ignored and can be removed.

The creation actions are not switches for an existing deployment. If creation
partially fails, inspect the error and retry the **same** mode. To choose the
other mode, the supported prototype path is to delete the prototype resources
and create them again; deletion permanently removes databases, blobs, queue
data, images and logs. Back up anything needed first. The retained resource
group's tag is updated by the next creation.

For the local interactive quickstart, prefix the command with
`DEPLOYMENT_MODE=warm` or `DEPLOYMENT_MODE=cold`; without it, cold is used.
It records the same Azure tag, which later GitHub deployments use. For recovery
of an existing warm environment, set `DEPLOYMENT_MODE=warm` on the recovery
command as well. See [advanced deployment](azure-advanced-deployment.md).
Do not deploy example parameters unchanged.

## Existing deployments without a saved mode

Older deployments may not have the tag. Do not guess or recreate resources
just to add it. Check the selected subscription and group, then list the
configured replica counts:

```bash
az account show --output table
az containerapp list --resource-group "<resource-group>" \
  --query "[].{name:name,min:properties.template.scale.minReplicas,max:properties.template.scale.maxReplicas}" \
  --output table
```

Confirm all five web/API apps exist and match one column of the table above.
If any are missing, have mixed settings, or have been manually customised,
stop and investigate before adopting a mode. Once verified, obtain the
resource group ID from Azure Portal and merge the matching `cold` or `warm`
value into its tags:

```bash
az tag update --resource-id "<resource-group-id>" --operation merge \
  --tags pd-deployment-mode="<cold-or-warm>"
```

This adds metadata only; it does not change the apps. Check the tag and
replica settings, then run **Deploy prototype changes**. If the tag and live
settings disagree, the workflow stops rather than switching them.

Creation and reconciliation have run successfully in Azure. The mode-change
and recovery checks, and newer immutable-creation and targeted-build changes,
still require live validation.

Compare actual consumption in Cost Management. Warm compute, SQL, private
endpoints, registry, logs, alerts and other resources can incur charges;
budgets do not cap them. Production capacity must be chosen from measured load
and agreed availability, recovery and cost objectives.
