# CI and prototype workflows

The [CI workflow](../.github/workflows/ci.yml) runs on pushes and pull requests
to `main`, and manually. It restores, builds and tests the solution, runs
deployment-script tests, checks transitive NuGet vulnerabilities and performs
dependency review on pull requests. A manually dispatched run on `main` can
also build images and save an image-digest manifest. Select `all` to build
all eight images and save an application plan, or select one app to build
only that image for **Deploy one prototype target**. A single-app build does
not produce a reviewed application plan; CI tests still run.
Check the run itself for current results; a green CI run does not prove a live
Azure deployment or production readiness.

CI also runs a simulated customer-to-staff browser journey and a separate
disposable SQL job covering SQL integration, SQL-backed browser journeys
(including submitted corrections) and the Service Bus emulator. These use
fictional data and simulated identities, not live Entra or Azure services.
Several other test projects are outside the solution and are not run by this
workflow; see [test scope and limitations](../tests/README.md).

## Prototype operations

Follow the [prototype lifecycle guide](AZURE_PROTOTYPE_GUIDE.md) and
[one-time setup](azure-on-demand-setup.md), not a workflow name alone:

| Workflow | Purpose |
| --- | --- |
| Create prototype - cold | Build and create the prototype with web/API scale-to-zero |
| Create prototype - warm | Build and create the prototype with warm web/API replicas |
| Deploy prototype changes | Reconcile changes to an existing prototype |
| Delete prototype resources | Delete recognized resources **and their data** |
| Deploy reviewed application plan | Apply a reviewed plan from a successful build run |
| Deploy one prototype target | Release one selected target from a build run |
| Run prototype database bootstrap | Run the bootstrap image from a build run |
| Preview or apply prototype infrastructure | Review and apply infrastructure changes |

Review the workflow summary, plan, schema compatibility and impact before
applying. Changes can delete resources or data. Database migrations can make
an older image incompatible; image rollback does not roll back schema or data.
The prototype workflows serialize through their shared concurrency group.
Updated worker and scaling behavior has not been fully validated live. Earlier
creation and reconciliation runs succeeded in Azure; the newer immutable
creation and targeted-build changes still require live validation.
GitHub creation records verified image baselines for subsequent selective updates.
The first reconciliation may still run bootstrap to establish a safe
foundation migration baseline. Deletion continues to remove the registry.

## Mode changes and rollback

Choose a cold or warm creation action. Deploy prototype changes reads the
mode saved on the Azure resource group and refuses inconsistent replica
settings. See [deployment modes](deployment-modes.md) for steps and recovery.

There is no automated whole-system rollback. The individual-target release
workflow can deploy an older image from an available build manifest with
explicit rollback approval. Review database, configuration and contract
compatibility first; it does not reverse migrations or restore data. Follow
the [individual release guidance](AZURE_PROTOTYPE_GUIDE.md#release-changes-to-an-existing-prototype).
