# CI and prototype workflows

The [CI workflow](../.github/workflows/ci.yml) runs on pushes and pull requests
to `main`, and manually. It restores, builds and tests the solution, runs
deployment-script tests, checks transitive NuGet vulnerabilities and performs
dependency review on pull requests. A manually dispatched run on `main` can
also build images and save an application plan and image-digest manifest.
Check the run itself for current results; a green CI run does not prove a live
Azure deployment or production readiness.

## Prototype operations

Follow the [prototype lifecycle guide](AZURE_PROTOTYPE_GUIDE.md) and
[one-time setup](azure-on-demand-setup.md), not a workflow name alone:

| Workflow | Purpose |
| --- | --- |
| Create prototype | Build and create the prototype resources |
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
Updated worker, scale and deployment behavior has not been fully validated live.

## Mode changes and rollback

The prototype workflows use the app modules' cold defaults; there is no
supported one-click warm/cold switch. See [deployment modes](deployment-modes.md)
before planning a different configuration.

There is no automated whole-system rollback. The individual-target release
workflow can deploy an older image from an available build manifest with
explicit rollback approval. Review database, configuration and contract
compatibility first; it does not reverse migrations or restore data. Follow
the [individual release guidance](AZURE_PROTOTYPE_GUIDE.md#release-changes-to-an-existing-prototype).
