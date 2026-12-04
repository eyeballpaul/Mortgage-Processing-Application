# Quick Start: Cold vs. Warm Deployment Modes

**Last Updated:** December 2024  
**Purpose:** Deploy your mortgage application in cost-optimized (cold) or performance-optimized (warm) modes  
**Target Audience:** Developers, DevOps engineers, demo/testing teams

---

## 📋 Table of Contents

- [TL;DR](#tldr) - 30-second overview
- [Quick Reference Table](#quick-reference-table) - Cold vs. Warm comparison
- [Deployment Commands](#deployment-commands) - Ready-to-use CLI commands
- [What Changed?](#what-changed) - File-by-file changes
- [Switching Modes](#switching-modes) - How to toggle between cold and warm
- [Why This Matters](#why-this-matters) - Understanding cold starts
- [Migration Path](#migration-path) - Roadmap for different environments
- [Examples](#examples) - Real-world usage scenarios
- [Health Check Details](#health-check-details) - How monitoring works
- [Troubleshooting](#troubleshooting) - Common issues and fixes
- [For More Info](#for-more-info) - Links and resources

---

## TL;DR

Your deployment now supports two modes to balance **cost** vs **performance**:

| Feature | **Cold Mode** (Default) | **Warm Mode** |
|---------|---|---|
| **Scaling** | 0 → 2/3 replicas | 1 → 2/3 replicas |
| **Cold Starts** | 5-15 seconds on first request | Instant responses |
| **Health Checks** | Disabled | Enabled |
| **Monthly Cost** | ~$25-30 | ~$180-225 |
| **Best For** | Development, testing | Demos, internal testing |

---

## Quick Reference Table

**Choose your deployment mode based on your use case:**

| Use Case | Mode | Why | Duration | Cost |
|----------|------|-----|----------|------|
| **Development** | COLD | Save money, don't mind startup delay | Ongoing | ~$25-30/month |
| **Demo Tomorrow** | WARM | Need instant response, temporary | Until demo ends | ~$150-200/month |
| **QA Testing** | WARM | Testers shouldn't wait for cold starts | Sprint duration | ~$150-200/month |
| **Internal UAT** | WARM | Staff need responsive app | 1-2 weeks | ~$150-200/month |
| **Back to Dev** | COLD | Demo done, resume cost-saving | Ongoing | ~$25-30/month |

---

## Deployment Commands

### Cold Deployment (Cost-Optimized)

**When to use:** Development, maintaining cost savings  
**Result:** Apps scale to 0 when idle  
**Cost:** ~$25-30/month  
**First request latency:** 5-15 seconds  

Default behavior - no changes needed:
```bash
az deployment group create \
  --resource-group <your-resource-group> \
  --template-file infra/main.bicep \
  --parameters infra/example.bicepparam
```

### Warm Deployment (Performance-Optimized)

**When to use:** Demos, testing, staging, need instant responses  
**Result:** Apps keep minimum 1 replica always running  
**Cost:** ~$180-225/month  
**First request latency:** <100ms (instant)  

Keep everything warm with health checks:
```bash
az deployment group create \
  --resource-group <your-resource-group> \
  --template-file infra/main.bicep \
  --parameters infra/warm-deployment.bicepparam
```

---

## What Changed?

### New Parameters in `main.bicep`

These three new parameters control deployment mode behavior across all apps:

```bicep
// Choose which mode to deploy
// Options: 'cold' (scale to 0) or 'warm' (minimum 1 replica)
// Default: 'cold' (cost-optimized)
param deploymentMode string = 'cold'

// Enable/disable readiness probes (Kubernetes-style health checks)
// Only used when deploymentMode is 'warm'
// Prevents traffic routing to unhealthy replicas
param enableHealthChecks bool = true

// Enable/disable liveness probes (monitors app health)
// Only used when deploymentMode is 'warm'
// Triggers automatic restart of unhealthy replicas
param enableLivenessChecks bool = true
```

### New Parameter File

**`infra/warm-deployment.bicepparam`**
- Ready-to-use configuration for warm deployments
- Pre-configured with `deploymentMode='warm'`
- Copy or reference this file for quick warm deployments
- Contains all credentials and settings from example.bicepparam

### Updated App Bicep Files

All these files now support deployment modes:
- `infra/apps/mortgage-api.bicep` - API, 0→2/3 replicas
- `infra/apps/products-api.bicep` - API, 0→2/3 replicas
- `infra/apps/eligibility-api.bicep` - API, 0→2/3 replicas
- `infra/apps/staff-web.bicep` - Web app, 0→1/2 replicas
- `infra/apps/mortgages-web.bicep` - Web app, 0→1/2 replicas

**Each app now:**
- Accepts `deploymentMode`, `enableHealthChecks`, `enableLivenessChecks` parameters from main.bicep
- Conditionally applies health check probes only in warm mode
- Adjusts `minReplicas` and `maxReplicas` based on deployment mode
- Uses same logic across all 5 apps (consistent behavior)

## Switching Modes

### Key Points About Mode Switching

✅ **Non-Destructive** - No data loss, completely reversible  
✅ **Instant** - Change takes effect within minutes  
✅ **Safe** - Existing replicas keep serving requests during transition  
✅ **Cost-Efficient** - Switch modes multiple times without penalty  

### Via GitHub Actions (Recommended for most users)

**No command line needed!** Use the UI:

1. Go to GitHub → **Actions** → **"Deploy in Warm Mode"**
2. Click **"Run workflow"**
3. Select `action`, `environment`, optional `reason`
4. Watch deployment progress (10-15 minutes)

See [GitHub Actions Guide](docs/github-actions-warm-deployment.md) for details.

### Via Azure CLI (For automation/scripting)

Switch to warm:
```bash
az deployment group create \
  --resource-group <your-resource-group> \
  --template-file infra/main.bicep \
  --parameters infra/example.bicepparam \
  --parameters deploymentMode='warm'
```

Switch back to cold:
```bash
az deployment group create \
  --resource-group <your-resource-group> \
  --template-file infra/main.bicep \
  --parameters infra/warm-deployment.bicepparam \
  --parameters deploymentMode='cold'
```

### What Happens During Mode Switch?

| Step | Timeline | What Happens |
|------|----------|-------------|
| 1. Deploy | Immediate | Azure receives new Bicep configuration |
| 2. Update | 1-2 min | Azure creates/destroys replicas as needed |
| 3. Health | Ongoing | Health checks start (warm) or stop (cold) |
| 4. Ready | 5-10 min | All changes applied and verified |

**Important:** No service interruption. Existing replicas keep handling requests while new configuration is applied.

## Why This Matters

### Cold Start Problem
When your apps scale to 0 (cost-saving), the first request causes a "cold start":
1. Container Apps spins up a new replica
2. .NET Core startup takes 5-15 seconds
3. SQL connection and database resume can add 30+ seconds
4. First user waits 30-45 seconds for a response

**Result**: Demo environments, internal testing, and integration tests all hit poor performance.

### Warm Deployment Solution
Warm mode keeps **at least 1 replica of each app running all the time**:
- Requests get instant responses (~100ms)
- Health checks ensure replicas stay responsive
- Higher max replicas (3 for APIs, 2 for web apps) handle load spikes
- Cost increase is predictable (~$150-200/month for warm vs ~$25-30 for cold)

## Migration Path

### Today
- **Cost**: ~$25-30/month (cold, idle prototype)
- **UX**: Acceptable for development
- **Cold Starts**: Yes, expected

### Add Warm Mode (This PR)
- **Cost Option 1**: Cold mode (keep at $25-30/month)
- **Cost Option 2**: Warm mode (increase to $180-225/month for better UX)
- **UX**: Choose based on use case

### Tomorrow (Production)
- **Recommendation**: Migrate to production Azure services
  - App Service for web apps (better autoscaling)
  - Container Instances or AKS for APIs
  - See [Production Readiness Roadmap](../docs/production-readiness-roadmap.md)

## Examples

### Setup a Warm Demo Environment
```bash
# 1. Create parameters file
cp infra/warm-deployment.bicepparam infra/demo-deployment.bicepparam

# 2. Edit demo-deployment.bicepparam with your credentials
# 3. Deploy
az deployment group create \
  --resource-group mortgage-demo \
  --template-file infra/main.bicep \
  --parameters infra/demo-deployment.bicepparam

# 4. Apps now warm and responsive!
```

### Keep Dev Cold, Make Testing Warm
```bash
# Dev environment (cold, cheap)
az deployment group create \
  --resource-group mortgage-dev \
  --template-file infra/main.bicep \
  --parameters infra/example.bicepparam \
  --parameters deploymentMode='cold'

# Testing environment (warm, responsive)
az deployment group create \
  --resource-group mortgage-testing \
  --template-file infra/main.bicep \
  --parameters infra/example.bicepparam \
  --parameters deploymentMode='warm'
```

### Temporarily Go Warm for a Demo
```bash
# Before demo: add replicas
az deployment group create \
  --resource-group mortgage-demo \
  --template-file infra/main.bicep \
  --parameters infra/warm-deployment.bicepparam

# ... run demo ...

# After demo: go back to cold to save costs
az deployment group create \
  --resource-group mortgage-demo \
  --template-file infra/main.bicep \
  --parameters infra/example.bicepparam \
  --parameters deploymentMode='cold'
```

## Health Check Details

When running in warm mode, Container Apps monitors two health endpoints:

- **`/health/ready`** (Readiness Probe)
  - Checked every 10 seconds
  - Fails if 3 consecutive checks fail
  - Prevents traffic routing if unhealthy
  - Apps start returning 200 when ready to serve traffic

- **`/health/live`** (Liveness Probe)
  - Checked every 30 seconds
  - Fails if 3 consecutive checks fail
  - Triggers Container Apps to restart the replica if unhealthy
  - Keeps stuck apps from blocking traffic

These probes are **disabled in cold mode** to minimize startup load on the first request.

## For More Info

- **Detailed Guide**: See [Deployment Modes Documentation](../docs/deployment-modes.md)
- **Azure Container Apps Scaling**: https://learn.microsoft.com/en-us/azure/container-apps/scale-app
- **Health Probes**: https://learn.microsoft.com/en-us/azure/container-apps/health-probes

## Troubleshooting

**Q: I deployed with `deploymentMode='warm'` but apps still have 0 replicas**
- Wait 2-3 minutes for the deployment to complete
- Verify the deployment succeeded: `az deployment group show --resource-group <rg> --name <deployment-name>`
- Check Container App settings: `az containerapp show --name <app-name> --resource-group <rg> --query 'properties.template.scale'`

**Q: Apps keep scaling down in warm mode**
- Ensure you're using `infra/warm-deployment.bicepparam` or explicitly setting `deploymentMode='warm'`
- Check if health checks are failing (look in Container Apps logs)
- Verify `.NET` app health endpoints are implemented and return 200

**Q: Health checks are failing**
- Application may not implement `/health/ready` and `/health/live` endpoints
- Check application startup logs for initialization errors
- Temporarily disable health checks: `enableHealthChecks=false` for debugging

**Q: Can I use custom health check intervals?**
- Currently not parameterized (would need to edit bicep files directly)
- Future enhancement: add `healthCheckPeriodSeconds` parameter
- File an issue if this is important for your use case
