# Deployment Modes: Cold vs. Warm

This guide explains how to deploy the application in two different modes optimized for different use cases: **cold** deployment (cost-optimized) and **warm** deployment (performance-optimized).

## Overview

The deployment infrastructure supports two modes controlled by the `deploymentMode` parameter:

### Cold Deployment Mode (Default)
- **Scaling**: Apps scale down to 0 replicas when idle
- **Health Checks**: Disabled to minimize startup overhead
- **Cost**: Lowest - only pay for active workloads
- **Response Time**: First request experiences cold start (5-15 seconds)
- **Best For**: Development, testing, prototypes with infrequent usage

### Warm Deployment Mode
- **Scaling**: Apps maintain minimum 1 replica always running
- **Health Checks**: Enabled for responsive health management
- **Cost**: Higher - continuous instance cost even when idle
- **Response Time**: Instant - requests get immediate response
- **Best For**: Demo environments, internal testing, minimizing cold starts

## Deployment Configuration

### Using Cold Mode (Default)

The default deployment uses cold mode. To deploy normally:

```bash
az deployment group create \
  --resource-group <your-resource-group> \
  --template-file infra/main.bicep \
  --parameters infra/example.bicepparam
```

No additional configuration is needed - `deploymentMode` defaults to `'cold'`.

### Using Warm Mode

To deploy in warm mode, use the warm deployment parameters file:

```bash
az deployment group create \
  --resource-group <your-resource-group> \
  --template-file infra/main.bicep \
  --parameters infra/warm-deployment.bicepparam
```

Or explicitly set the parameter when deploying:

```bash
az deployment group create \
  --resource-group <your-resource-group> \
  --template-file infra/main.bicep \
  --parameters infra/example.bicepparam \
  --parameters deploymentMode='warm'
```

## Configuration Options

The deployment mode is controlled by these parameters:

```bicep
// Deployment mode: 'cold' (scale to 0) or 'warm' (minimum 1 replica)
param deploymentMode string = 'cold'

// Enable readiness probes for warm deployments
param enableHealthChecks bool = true

// Enable liveness probes for warm deployments  
param enableLivenessChecks bool = true
```

### Advanced Configuration

You can customize health check behavior independently:

```bash
# Warm deployment with liveness checks only (no readiness checks)
az deployment group create \
  --resource-group <your-resource-group> \
  --template-file infra/main.bicep \
  --parameters infra/example.bicepparam \
  --parameters deploymentMode='warm' \
  --parameters enableHealthChecks=false \
  --parameters enableLivenessChecks=true
```

## Affected Applications

The following applications are configured for scaling and health check management:

- **APIs** (Mortgage API, Products API, Eligibility API)
  - Cold: 0 → 2 replicas
  - Warm: 1 → 3 replicas
  
- **Web Apps** (Mortgages Web, Staff Web)
  - Cold: 0 → 1 replica
  - Warm: 1 → 2 replicas
  
- **Workers** (Outbox Publisher, Notifications Worker, Database Bootstrap)
  - Not affected by user-facing deployment mode parameters
  - Configured separately for event-driven scaling

## Cold Start Mitigation in Warm Mode

When deployed in warm mode:

1. **Minimum Replicas**: Each app maintains at least 1 running instance
2. **Health Checks**: Enabled to ensure instances remain responsive
   - **Readiness Probe** (`/health/ready`): Prevents traffic during startup
   - **Liveness Probe** (`/health/live`): Triggers restart if health endpoint fails
3. **Higher Replica Ceiling**: Apps can scale up to 3 replicas (APIs) or 2 (Web apps) under load

## Cost Comparison

### Cold Mode Monthly Estimate (Idle Prototype)
- Registry: ~$5
- SQL Server: ~$15 (free tier allowance limit)
- VNet & Private Endpoints: ~$5
- Idle Container Apps: ~$0 (no running replicas)
- **Estimated Total**: ~$25-30/month

### Warm Mode Monthly Estimate (Always-On Prototype)
- Registry: ~$5
- SQL Server: ~$15 (free tier allowance limit)
- VNet & Private Endpoints: ~$5
- Running Container Apps (minimum 1 per app × 7 apps): ~$150-200
- **Estimated Total**: ~$180-225/month

**Note**: These estimates are approximate and based on Azure pricing at the time of writing. Check [Azure Pricing Calculator](https://azure.microsoft.com/en-us/pricing/calculator/) for current rates.

## Switching Between Modes

You can switch between modes by redeploying with different parameters:

```bash
# Switch from cold to warm
az deployment group create \
  --resource-group <your-resource-group> \
  --template-file infra/main.bicep \
  --parameters infra/example.bicepparam \
  --parameters deploymentMode='warm'
```

The deployment is **idempotent** - redeploying with the same parameters won't cause disruption. Switching modes updates:
- Minimum replica count
- Maximum replica count  
- Health check probes (enabled/disabled)

Existing application data and databases remain unchanged.

## Monitoring Deployment Mode

### View Current Configuration

```bash
# Check the current minReplicas setting for Mortgage API
az containerapp show \
  --name mortgage-api \
  --resource-group <your-resource-group> \
  --query 'properties.template.scale'
```

### Monitor Scaling Behavior

In Azure Portal:
1. Navigate to your Container Apps environment
2. Select an application
3. Go to **Overview** → **Metrics**
4. Select "Replica Count" to see active instances over time

### Health Check Logs

For warm deployments, health check status appears in Container Apps logs:
- Successful probes don't appear in logs
- Probe failures appear with health check diagnostics
- Monitor from Portal → Container App → **Log Stream**

## Best Practices

### For Development/Testing (Cold Mode)
- Use default cold deployment
- Acceptable to wait 5-15 seconds for first request
- Monitor logs for cold-start issues
- Good for cost optimization

### For Demos/Internal Testing (Warm Mode)
- Use warm deployment
- Demonstrates responsive application behavior
- Eliminates unpredictable delays from cold starts
- Useful for stakeholder demos and QA environments
- Budget for continuous instance cost

### Transitioning to Production
- For production workloads, consider:
  - **Azure App Service** with autoscaling for web apps
  - **Azure Container Instances** for dedicated APIs
  - **Azure Kubernetes Service (AKS)** for orchestration
  - See [Production Readiness Roadmap](production-readiness-roadmap.md)

## Troubleshooting

### Apps Not Staying Warm
If replicas keep scaling to 0 in warm mode:
- Verify `deploymentMode` parameter is set to `'warm'`
- Check if deployment command succeeded without errors
- Verify Container Apps are in the same environment
- Look for failed health checks preventing traffic assignment

### High Cold Start Times
In cold mode, if startup is slower than expected:
- Check application logs for initialization delays
- Review if dependent services are cold-starting simultaneously
- Consider using warm mode for critical paths
- Monitor SQL database resume time (can add 30+ seconds)

### Health Check Failures in Warm Mode
If health checks are failing:
- Verify endpoints `/health/ready` and `/health/live` are implemented
- Check application startup logs for initialization issues
- Review health check configuration (periodSeconds, failureThreshold)
- Consider temporarily reducing readiness probe frequency during testing

## Configuration Examples

### Create a Warm Deployment Parameters File

Copy `example.bicepparam` and modify:

```bicepparam
// warm-testing.bicepparam
using './main.bicep'

// ... all standard parameters ...

param deploymentMode = 'warm'
param enableHealthChecks = true
param enableLivenessChecks = true
```

Deploy with:
```bash
az deployment group create \
  --resource-group mortgage-demo \
  --template-file infra/main.bicep \
  --parameters infra/warm-testing.bicepparam
```

### Programmatic Deployment (PowerShell)

```powershell
$params = @{
    ResourceGroupName     = "mortgage-demo"
    TemplateFile          = "infra/main.bicep"
    TemplateParameterFile = "infra/example.bicepparam"
    deploymentMode        = "warm"
    enableHealthChecks    = $true
}

New-AzResourceGroupDeployment @params
```

### Programmatic Deployment (Azure CLI with JSON)

```bash
cat > deploy-params.json <<EOF
{
  "deploymentMode": { "value": "warm" },
  "enableHealthChecks": { "value": true },
  "enableLivenessChecks": { "value": true }
}
EOF

az deployment group create \
  --resource-group mortgage-demo \
  --template-file infra/main.bicep \
  --parameters infra/example.bicepparam deploy-params.json
```

## Related Documentation

- [Azure Advanced Deployment Guide](azure-advanced-deployment.md)
- [Production Readiness Roadmap](production-readiness-roadmap.md)
- [Azure Container Apps Scaling Documentation](https://learn.microsoft.com/en-us/azure/container-apps/scale-app)
- [Health Probes in Container Apps](https://learn.microsoft.com/en-us/azure/container-apps/health-probes)
