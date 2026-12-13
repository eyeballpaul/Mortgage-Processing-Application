# Deployment procedures

These procedures are for a disposable, fictional-data prototype. Azure costs
money, and delete or reconciliation operations can remove data.

## Choose a procedure

1. New Azure, Entra or GitHub setup: follow
   [setup from scratch](azure-setup-from-scratch.md), then
   [on-demand setup](azure-on-demand-setup.md).
2. Already configured: follow
   [create, deploy changes or delete](AZURE_PROTOTYPE_GUIDE.md#run-the-workflows).
3. Manual deployment, notifications or troubleshooting: use the
   [advanced guide](azure-advanced-deployment.md).
4. Reviewed selective release or migration: follow the
   [release procedure](AZURE_PROTOTYPE_GUIDE.md#release-changes-to-an-existing-prototype).

## Before applying

- Confirm subscription, resource group, branch, resource ownership and estimated
  charges. Never enter real customer data.
- Review the workflow plan, affected resources, deletions, app image digests,
  database changes and compatibility with both old and new revisions.
- Preserve any required data and verify the recovery approach. Prototype
  backup and restore are not a complete or tested production recovery plan.
- Check CI and configuration; do not put secrets in Git, logs or chat.

## After applying

Check the workflow result and Azure resources, then perform the fictional-data
checks in the [lifecycle guide](AZURE_PROTOTYPE_GUIDE.md#run-the-workflows).
An optional operator-key deep check can wake SQL and apps and does not cover
the whole journey. Review logs, notification processing and costs. Failed
deployments may leave partial changes or billable resources; they do not
automatically roll back.

See [CI/CD](CI_CD_PIPELINES.md) before selecting workflows and
[deployment modes](deployment-modes.md) to choose cold or warm. There is no
automated whole-system rollback.
