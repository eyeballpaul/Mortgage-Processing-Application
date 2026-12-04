# GitHub Actions for Warm Deployment

## Overview

The `deploy-warm.yml` workflow allows you to deploy your infrastructure in warm mode directly from GitHub Actions, without needing to run commands manually.

## Features

✅ **One-Click Deployment** - Deploy warm mode from GitHub UI  
✅ **Environment Support** - Deploy to dev, staging, or prod  
✅ **Automatic Verification** - Checks scaling configuration after deployment  
✅ **Audit Trail** - Logs reason for mode change  
✅ **Easy Rollback** - Switch back to cold mode anytime  

## Setup

### Prerequisites

Your repository needs these GitHub secrets/variables already configured (they should exist from your current setup):

**Variables:**
- `AZURE_CLIENT_ID` - Service principal client ID
- `AZURE_TENANT_ID` - Azure tenant ID
- `AZURE_SUBSCRIPTION_ID` - Azure subscription ID
- `AZURE_RESOURCE_GROUP_DEV` - Dev resource group name
- `AZURE_RESOURCE_GROUP_STAGING` - Staging resource group name (optional)
- `AZURE_RESOURCE_GROUP_PROD` - Prod resource group name (optional)

If you only have one resource group, modify the workflow to use a fixed value or add the missing variables.

## Usage

### Deploy to Warm Mode

1. Go to **Actions** → **Deploy in Warm Mode**
2. Click **Run workflow**
3. Select parameters:
   - **Action**: `warm` (or `cold` to switch back)
   - **Environment**: `dev` (or `staging`/`prod`)
   - **Reason** (optional): e.g., "Demo environment setup" or "Team testing"
4. Click **Run workflow**

The workflow will:
- ✓ Authenticate to Azure
- ✓ Deploy infrastructure with warm scaling
- ✓ Verify all apps have minimum 1 replica
- ✓ Provide status summary

### Switch Back to Cold Mode

Same as above, but select **Action: `cold`** in step 3.

## Workflow Details

### Inputs

| Input | Required | Options | Default | Description |
|-------|----------|---------|---------|-------------|
| `action` | Yes | `warm`, `cold` | - | Deploy mode |
| `environment` | Yes | `dev`, `staging`, `prod` | `dev` | Target environment |
| `reason` | No | Any text | "Manual deployment mode change" | Audit trail reason |

### What Happens

```mermaid
graph LR
    A["Run Workflow"] -->|Select action & env| B["Authenticate Azure"]
    B --> C["Validate Resource Group"]
    C --> D["Deploy with bicep"]
    D --> E["Wait for Completion"]
    E --> F["Verify Scaling Config"]
    F --> G["Artifact Summary"]
    G --> H["✓ Complete"]
```

### Outputs

- **Logs** - Full deployment logs in GitHub Actions
- **Summary** - Deployment summary artifact with:
  - Environment and mode
  - Resource group
  - Timestamp
  - Reason for change
  - Success/failure status

## Examples

### Example 1: Prepare Demo Environment

1. Go to **Actions** → **Deploy in Warm Mode**
2. Run workflow with:
   - Action: `warm`
   - Environment: `dev`
   - Reason: `Preparing for stakeholder demo Tuesday`

Result: Dev environment is warm and responsive for the demo.

### Example 2: Save Costs After Demo

1. Go to **Actions** → **Deploy in Warm Mode**
2. Run workflow with:
   - Action: `cold`
   - Environment: `dev`
   - Reason: `Demo completed, returning to cost-optimized mode`

Result: Dev environment scales back to 0, reducing monthly costs.

### Example 3: Switch Staging to Warm for QA

1. Go to **Actions** → **Deploy in Warm Mode**
2. Run workflow with:
   - Action: `warm`
   - Environment: `staging`
   - Reason: `QA testing round 3 - need responsive environment`

Result: Staging environment stays warm for QA testing.

## Monitoring Deployment

### During Deployment

The workflow shows real-time status:
- 🔵 Authenticating to Azure
- ⏳ Deploying infrastructure
- 🔄 Waiting for completion
- ✓ Verifying configuration
- ✓ Complete

### Check Scaling Configuration

After deployment, verify it worked:

```bash
# Check mortgage-api scaling
az containerapp show \
  --name mortgage-api \
  --resource-group <your-resource-group> \
  --query 'properties.template.scale'

# Output in warm mode: { "minReplicas": 1, "maxReplicas": 3 }
# Output in cold mode:  { "minReplicas": 0, "maxReplicas": 2 }
```

## Troubleshooting

### "Resource group does not exist"
**Problem:** The workflow can't find your resource group  
**Solution:** Verify `AZURE_RESOURCE_GROUP_DEV` variable is set correctly

### Deployment times out
**Problem:** Deployment takes more than 30 minutes  
**Solution:** 
- Check Azure Portal for any failed resources
- Look at deployment logs in Azure Portal
- Try re-running the workflow

### Scaling configuration doesn't match expected values
**Problem:** App still has 0 minReplicas in warm mode  
**Solution:**
- Deployment may still be in progress (takes 5-10 mins)
- Verify the workflow completed successfully
- Check if health checks are preventing traffic (check Container App logs)

### Authentication fails
**Problem:** "Sign in to Azure" step fails  
**Solution:**
- Verify `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID` are set
- Confirm service principal has permissions in Azure subscription
- Check if credentials have expired

## Customization

### Add More Environments

Edit `.github/workflows/deploy-warm.yml` to add more environments:

```yaml
environment:
  type: choice
  options:
    - dev
    - staging
    - prod
    - testing  # Add new environment
```

Then add the resource group mapping in the `config` step:

```bash
testing)
  echo "resource_group=${{ vars.AZURE_RESOURCE_GROUP_TESTING }}" >> $GITHUB_OUTPUT
  ;;
```

And add the variable to your repository settings.

### Auto-Deploy to Warm on Schedule

Create a scheduled workflow that deploys warm every morning before work:

Create `.github/workflows/warm-on-schedule.yml`:

```yaml
name: Schedule Warm Deployment

on:
  schedule:
    # 7 AM UTC every weekday (Mon-Fri)
    - cron: '0 7 * * 1-5'

jobs:
  deploy:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v3
      - uses: azure/login@v3
        with:
          client-id: ${{ vars.AZURE_CLIENT_ID }}
          tenant-id: ${{ vars.AZURE_TENANT_ID }}
          subscription-id: ${{ vars.AZURE_SUBSCRIPTION_ID }}
      - run: |
          az deployment group create \
            --name "auto-warm-$(date +%s)" \
            --resource-group "${{ vars.AZURE_RESOURCE_GROUP_DEV }}" \
            --template-file infra/main.bicep \
            --parameters infra/example.bicepparam \
            --parameters deploymentMode='warm'
```

### Auto-Deploy to Cold on Schedule

Similar to above, but for cost optimization at the end of the day:

```yaml
schedule:
  # 6 PM UTC every weekday (Mon-Fri)
  - cron: '0 18 * * 1-5'
```

Then deploy with `deploymentMode='cold'`.

## Integration with CI/CD

### After Building Images

You can trigger warm deployment automatically after successful image builds:

```yaml
name: Build and Deploy Warm

on:
  workflow_run:
    workflows: ["Build Images"]
    types: [completed]

jobs:
  deploy-warm:
    if: ${{ github.event.workflow_run.conclusion == 'success' }}
    runs-on: ubuntu-latest
    steps:
      # ... (login steps) ...
      - run: |
          az deployment group create \
            --name "auto-warm-$(date +%s)" \
            --resource-group "${{ vars.AZURE_RESOURCE_GROUP_DEV }}" \
            --template-file infra/main.bicep \
            --parameters infra/example.bicepparam \
            --parameters deploymentMode='warm'
```

## Security Considerations

✓ **Federated Credentials** - Uses OIDC, no stored secrets  
✓ **Audit Trail** - Logs reason for each mode change  
✓ **Limited Scope** - Only allows deployment, no delete/reset permissions  
✓ **Environment Separation** - Different resource groups per environment  

## Cost Tracking

After deploying warm mode, monitor your costs:

```bash
# View Container Apps costs for the month
az monitor metrics list \
  --resource-group <your-resource-group> \
  --resource-type "Microsoft.App/containerApps" \
  --metric-name "Replicas"
```

Typical warm deployment costs:
- **Dev/Test:** ~$150-200/month (always on)
- **Staging:** ~$150-200/month (always on)
- **Prod:** Plan separately based on requirements

## Related Documentation

- **[Deployment Modes Quick Start](../docs/deployment-modes-quick-start.md)** - Command-line usage
- **[Deployment Modes Guide](../docs/deployment-modes.md)** - Comprehensive details
- **[Main Deployment Workflow](./prototype-infrastructure.yml)** - Existing infrastructure workflow

## Support

**Question: Can I schedule auto-switching?**
Yes! See "Auto-Deploy to Warm on Schedule" section above.

**Question: What if deployment fails?**
GitHub Actions will show the failure. Check the logs and manually investigate in Azure Portal. You can retry the workflow.

**Question: Can I use this for production?**
Yes, but be aware of the monthly cost increase. Consider using this for pre-production environments and production deployment gates.

**Question: How do I know if deployment was successful?**
- Workflow status shows ✓ Success or ✗ Failed
- Download the deployment summary artifact for details
- Check Container App replica counts in Azure Portal
