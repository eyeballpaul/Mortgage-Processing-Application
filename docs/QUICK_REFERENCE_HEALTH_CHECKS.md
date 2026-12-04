# Health Checks Quick Reference

## TL;DR

**Are health checks always active when deployed to Azure?**
> **NO** ❌ - Health checks are **ONLY ACTIVE in warm mode**. In cold mode (scales to 0), health checks are **DISABLED** to avoid unnecessary costs.

## Quick Comparison

```
COLD MODE              WARM MODE
━━━━━━━━━━━━━━━━━━━━━ ━━━━━━━━━━━━━━━━━━━━━
✓ Scale to 0           ✗ Scale to 0
✓ Cost: $25-30/mo      ✗ Cost: $180-225/mo
✗ Health checks        ✓ Health checks
✗ No readiness probe   ✓ Readiness every 10s
✗ No liveness probe    ✓ Liveness every 30s
✗ 5-15s cold start     ✓ <100ms response
✓ Dev/test best       ✓ Prod/staging best
```

## Why Are They Disabled in Cold Mode?

Health probes would **force Azure to spin up instances** to respond to checks, which:
- ❌ Defeats the purpose of scaling to 0
- ❌ Wastes money on unnecessary startup
- ❌ Increases costs by ~$150-200/month

**Solution**: Health checks are disabled in cold mode via Bicep conditional logic.

## Deploy in Cold Mode (Scale to 0, No Health Checks)

### Via GitHub Actions
```
1. GitHub → Actions → "Deploy in cold mode"
2. Run workflow
3. Wait 10-15 minutes
Result: minReplicas=0, Health checks DISABLED
```

### Via Azure CLI
```bash
az deployment group create \
  --template-file infra/main.bicep \
  --parameters infra/example.bicepparam \
  --parameters deploymentMode='cold'
```

## Deploy in Warm Mode (Min 1 Replica, Health Checks ON)

### Via GitHub Actions
```
1. GitHub → Actions → "Deploy in Warm Mode"
2. Select: action='warm'
3. Select: environment='dev|staging|prod'
4. Run workflow
5. Wait 10-15 minutes
Result: minReplicas=1, Health checks ENABLED
```

### Via Azure CLI
```bash
az deployment group create \
  --template-file infra/main.bicep \
  --parameters infra/warm-deployment.bicepparam \
  --parameters deploymentMode='warm'
```

## How Health Checks Work (Warm Mode Only)

### Readiness Probe `/health/ready`
- **When**: Every 10 seconds
- **What**: Checks if app is ready for requests
- **On Failure**: Azure stops sending traffic to this replica
- **Response**: HTTP 200 = ready, 503 = not ready yet

### Liveness Probe `/health/live`
- **When**: Every 30 seconds
- **What**: Checks if process is alive and responding
- **On Failure**: Azure restarts the replica
- **Response**: HTTP 200 = alive, 503 = stuck/crashed

## Check Current Mode

```bash
# Which mode is deployed?
az containerapp show --name mortgage-api ... \
  --query 'properties.template.scale.minReplicas' -o tsv

# 0 = Cold mode (scales to 0)
# 1 = Warm mode (always at least 1 running)
```

## Verify Health Checks Status

```bash
# Are health probes configured?
az containerapp show --name mortgage-api ... \
  --query 'properties.template.containers[0].probes' -o json

# Empty/null = Cold mode (health checks disabled)
# Lists probes = Warm mode (health checks enabled)
```

## Cost Impact

| Mode | Cost/Month | Scaling | Health Checks |
|------|-----------|---------|---------------|
| Cold | $25-30 | 0 to 2 | ❌ Disabled |
| Warm | $180-225 | 1 to 3 | ✅ Enabled |
| Difference | +$155-195 | | |

## Solve "Cold Start Errors"

**Problem**: First request fails or times out
**Root Cause**: Container takes 5-15 seconds to start
**Solution**: Deploy in warm mode
```bash
az deployment group create ... --parameters deploymentMode='warm'
```
Result: Minimum 1 replica always running, <100ms response time

## Implementation Files

| Component | File | Lines | Note |
|-----------|------|-------|------|
| **Parameter Definition** | `infra/main.bicep` | 206-213 | deploymentMode param |
| **Cold Defaults** | `infra/example.bicepparam` | - | deploymentMode='cold' |
| **Warm Defaults** | `infra/warm-deployment.bicepparam` | - | deploymentMode='warm' |
| **Scaling Logic** | `infra/apps/mortgage-api.bicep` | 303-304 | minReplicas conditional |
| **Probe Logic** | `infra/apps/mortgage-api.bicep` | 352-371 | probes array conditional |
| **Cold Workflow** | `.github/workflows/deploy-cold.yml` | - | Deployment script |
| **Warm Workflow** | `.github/workflows/deploy-warm.yml` | - | Deployment script |
| **Health Endpoints** | `PD.Mortgages.Api/Program.cs` | - | /health/ready, /health/live |

## Mode Switching (Non-Destructive)

✅ **Data Preserved**
✅ **No Downtime**
✅ **Instant Effect**
✅ **Reversible Anytime**

```bash
# Currently cold: scale to 0, no health checks
# Decision: Try warm mode to avoid cold start errors

az deployment group create ... --parameters deploymentMode='warm'
# Wait 2-3 minutes for infrastructure update
# Now: 1 replica always running, health checks active

# Later: Decide to go back to cold mode (cost savings)
az deployment group create ... --parameters deploymentMode='cold'
# Wait 2-3 minutes
# Back to: scale to 0, no health checks
# Data is safe - everything preserved!
```

## Troubleshooting

### "Health checks failing" in Warm Mode
- ✅ This only happens in warm mode (expected)
- Check app logs for health check issues
- Verify endpoints return HTTP 200: `/health/ready`, `/health/live`
- Fix app health checks before redeploying

### "Cold starts are slow" in Cold Mode
- ✅ Expected: 5-15 second startup time
- Solution: Deploy in warm mode instead
- Warm mode costs ~$155/month more, but provides <100ms response time

### "Unexpected high costs"
- Check deployment mode: `az containerapp show ... --query '.properties.template.scale.minReplicas'`
- Should be 0 (cold) if trying to save money
- If showing 1, switch to cold mode: `--parameters deploymentMode='cold'`

## Related Documentation

- **Full Details**: [HEALTH_CHECKS_IMPLEMENTATION.md](./HEALTH_CHECKS_IMPLEMENTATION.md)
- **Deployment Modes**: [docs/deployment-modes-quick-start.md](./docs/deployment-modes-quick-start.md)
- **Azure Advanced**: [docs/azure-advanced-deployment.md](./docs/azure-advanced-deployment.md)
- **GitHub Actions**: [.github/workflows/deploy-cold.yml](./.github/workflows/deploy-cold.yml)
- **GitHub Actions**: [.github/workflows/deploy-warm.yml](./.github/workflows/deploy-warm.yml)

---

**Summary**: Health checks are **conditional** - enabled only in warm mode (always-on) and disabled in cold mode (scale-to-zero) to protect costs. ✅
