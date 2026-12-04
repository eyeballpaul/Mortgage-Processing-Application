# Cost Management Guide

**For**: DevOps, Finance, Decision Makers  
**Updated**: December 4, 2026  
**Time to Read**: 10 minutes  
**Purpose**: Understand, monitor, and optimize Azure costs

---

## 💰 Monthly Cost Breakdown

### COLD MODE (Scale to 0 - Cost-Optimized)

**When to Use**: Development, testing, staging, demo environments  
**Scaling**: minReplicas=0 (scales down when idle)  
**Health Checks**: Disabled (saves resources)

| Resource | Monthly Cost | Notes |
|----------|--------------|-------|
| **SQL Database (Mortgage)** | $15 | GP_S_Gen5, 2 vCores, always running |
| **SQL Database (Products)** | $10 | GP_S_Gen5, 1 vCore, always running |
| **SQL Database (Eligibility)** | $8 | GP_S_Gen5, 1 vCore, always running |
| **SQL Database (Customer Sessions)** | $12 | GP_S_Gen5, 2 vCores (session storage), always running |
| **Container Apps Ingress** | $1 | Minimal traffic in dev/staging |
| **Container Runtime** (3 APIs + 2 webs) | $5 | Only when processing requests (idle = $0) |
| **Storage Account** | $5 | Blob + document storage |
| **Service Bus** | $3 | Messaging queue (minimal traffic) |
| **Key Vault** | $1 | Secret storage |
| **Application Insights** | $5 | Logging and monitoring (1GB/month) |
| **Private Endpoints** | $1 | Virtual network connectivity |
| **Other** | $3 | Networking, misc |
| **TOTAL COLD MODE** | **$69** | Per environment |

### WARM MODE (Always-On - Reliability)

**When to Use**: Production, demos, testing that needs reliability  
**Scaling**: minReplicas=1 (always at least 1 running)  
**Health Checks**: Enabled (readiness & liveness probes)

| Resource | Monthly Cost | Notes |
|----------|--------------|-------|
| **SQL Database (Mortgage)** | $15 | Same as cold mode |
| **SQL Database (Products)** | $10 | Same as cold mode |
| **SQL Database (Eligibility)** | $8 | Same as cold mode |
| **SQL Database (Customer Sessions)** | $12 | Same as cold mode |
| **Container Apps Ingress** | $5 | More traffic, monitoring active |
| **Container Runtime** (Always-On) | $200 | 1 replica × 5 apps × $40/month |
| **Auto-Scaling Replicas** (Peak) | $30 | Additional replicas under load |
| **Storage Account** | $5 | Same as cold mode |
| **Service Bus** | $5 | More message traffic |
| **Key Vault** | $1 | Same as cold mode |
| **Application Insights** | $8 | More logging (2-3GB/month) |
| **Private Endpoints** | $1 | Same as cold mode |
| **Other** | $3 | Networking, misc |
| **TOTAL WARM MODE** | **$303** | Per environment |

### COST DIFFERENCE

```
Warm Mode Cost (always-on):  $303/month
Cold Mode Cost (scale to 0):  $69/month
                              ─────────
MONTHLY DIFFERENCE:          $234/month

Annual Difference:           $2,808/year
```

**Example**: Running warm mode in PROD + warm mode in STAGING = $606/month additional cost vs cold mode

---

## 📊 Cost Comparison by Scenario

### Scenario 1: Dev + Staging + Prod (All Cold)
```
Dev:     $69  × 1 env = $69
Staging: $69  × 1 env = $69
Prod:    $69  × 1 env = $69
─────────────────────────
TOTAL:                  $207/month
```

### Scenario 2: Dev + Staging Cold, Prod Warm
```
Dev:     $69  × 1 env = $69
Staging: $69  × 1 env = $69
Prod:    $303 × 1 env = $303
─────────────────────────
TOTAL:                  $441/month
```

### Scenario 3: Dev Cold, Staging Warm, Prod Warm
```
Dev:     $69  × 1 env = $69
Staging: $303 × 1 env = $303
Prod:    $303 × 1 env = $303
─────────────────────────
TOTAL:                  $675/month
```

### Scenario 4: All Warm (High Availability)
```
Dev:     $303 × 1 env = $303
Staging: $303 × 1 env = $303
Prod:    $303 × 1 env = $303
─────────────────────────
TOTAL:                  $909/month
```

---

## 🎯 Cost Optimization Strategies

### Strategy 1: Use Cold Mode by Default ⭐ RECOMMENDED

**Current Setup** ✅ Already configured this way

**How**: Deploy all environments in cold mode (scales to 0 when idle)

```bash
# Default deployment (cold mode)
az deployment group create \
  --template-file infra/main.bicep \
  --parameters infra/example.bicepparam \
  --parameters deploymentMode='cold'
# Monthly: $69 per environment
```

**Cost Savings**: $234/month per environment (vs warm)  
**Trade-off**: 5-15 second cold start on first request  
**Best For**: Dev, staging, non-critical environments

---

### Strategy 2: Warm Mode Only When Needed

**When to Activate**: 
- ✅ Production environment
- ✅ During product demos
- ✅ During testing that requires reliability
- ❌ Development (too expensive)
- ❌ Nightly hours (unused)

**Switch to Warm**:
```bash
# When needed
az deployment group create \
  --template-file infra/main.bicep \
  --parameters infra/warm-deployment.bicepparam \
  --parameters deploymentMode='warm'
# Monthly cost during this month: +$234
```

**Switch Back to Cold**:
```bash
# After demo/testing complete
az deployment group create \
  --template-file infra/main.bicep \
  --parameters infra/example.bicepparam \
  --parameters deploymentMode='cold'
# Back to $69/month
```

**Cost Impact**: Only pay warm cost during the hours/days you need it

---

### Strategy 3: Auto-Shutdown Unused Environments

**Scenario**: Staging environment only used during business hours

**Solution**: Use Azure Automation to shutdown at 6 PM, restart at 6 AM

```bash
# Create auto-shutdown rule (via Azure Portal)
# 1. Go to Cost Management → Cost alerts
# 2. Set up daily/weekly cost alerts
# 3. Use automation to trigger shutdown scripts at scheduled times

# Or use Azure CLI
az automation account create --resource-group RESOURCE_GROUP \
  --automation-account-name mortgage-autoshutdown
```

**Monthly Savings**: 
```
If staging used 8 hours/day (60% of day):
Warm cost with auto-shutdown: $303 × 0.40 = $121/month
Warm cost always-on:          $303/month
─────────────────────────────────────────
SAVINGS:                       $182/month
```

---

### Strategy 4: Right-Size Database Tier

**Current**: GP_S (General Purpose) - Good for most workloads

**Options**:

| Tier | vCores | DTU | Monthly Cost | Use Case |
|------|--------|-----|--------------|----------|
| **GP_S** | 2 | 50 | $15 | Current (dev/staging) |
| **B** | 1 | 5 | $5 | Very low traffic, dev-only |
| **P2** | 4 | 100 | $45 | High traffic, prod |

**Recommendation**: Keep current GP_S - good balance

---

### Strategy 5: Monitor Unused Resources

**Monthly Task**: Check for unused resources

```bash
# 1. List all resources
az resource list --resource-group RESOURCE_GROUP --output table

# 2. Check Application Insights data volume
# Azure Portal → Application Insights → Usage and estimated costs
# If <100MB/month: Consider reducing tier

# 3. Check storage usage
az storage account show-usage --name STORAGE_ACCOUNT

# 4. Delete unused resources (prototypes, old deployments)
az resource delete --ids $(az resource list --query \
  "[?contains(name, 'old-')].id" -o tsv)
```

---

## 📉 Cost Monitoring & Alerts

### Set Up Azure Cost Alerts

**Step 1: Enable Budgets**
```bash
# Azure Portal → Cost Management → Budgets
# 1. Click "+ Budget"
# 2. Set monthly limit (e.g., $500)
# 3. Set alert at 80% and 100% of budget
# 4. Add email notification
```

**Step 2: Enable Cost Anomaly Alerts**
```bash
# Azure Portal → Cost Management → Cost Alerts
# 1. Enable "Anomaly detection"
# 2. Receives alert if spending unusual for the resource
```

**Step 3: Monitor via Application Insights**
```
# Check resource costs directly in Azure Portal
# Settings → Pricing tier → View estimated cost
```

### Monthly Cost Review Checklist

**First of each month:**
- ✅ Check Azure cost dashboard for unexpected increases
- ✅ Compare month-to-month cost (use same period)
- ✅ Identify any resources not used
- ✅ Review deployment modes (all cold except when needed?)
- ✅ Check for accidentally deleted resources that re-created

---

## 🔄 Cost Management Decision Tree

```
Is this PRODUCTION?
├─ YES → Should we always be ready (warm) or occasional use (cold)?
│        ├─ ALWAYS READY (SLA required) → Warm mode ($303/mo)
│        └─ OCCASIONAL (cost sensitive) → Cold mode ($69/mo)
│
├─ NO (Dev/Staging) → How often used?
│        ├─ Every day → Cold mode is fine ($69/mo)
│        ├─ Sometimes → Cold mode ($69/mo)
│        └─ Never → DELETE it to save cost
│
└─ Save cost? → 
    ├─ Switch dev/staging to cold ($69/mo each)
    ├─ Delete unused environments
    ├─ Set up auto-shutdown for part-time use
    └─ Right-size database if over-provisioned
```

---

## 📋 Cost Optimization Checklist

| Task | Frequency | Current Status | Savings |
|------|-----------|-----------------|---------|
| Verify all dev/staging in cold mode | Weekly | ✅ Configured | $234/env/mo |
| Check for unused resources | Monthly | — | Varies |
| Review Application Insights volume | Monthly | — | $0-10/mo |
| Auto-shutdown part-time environments | One-time | — | $100-200/mo |
| Right-size database if needed | Quarterly | — | $0-100/mo |
| Review cost anomalies | Monthly | — | Prevents overages |

**Potential Total Savings**: $200-500/month with active management

---

## 🏆 Best Practice Configuration

### Recommended Setup for Cost-Conscious Deployment

```
Development Environment:
├─ Deployment Mode: COLD (scale to 0)
├─ Auto-shutdown: 6 PM - 6 AM (optional)
├─ Database: GP_S (General Purpose Single)
├─ Monitoring: Basic (Application Insights)
└─ Monthly Cost: $69

Staging Environment:
├─ Deployment Mode: COLD (scale to 0)
├─ Auto-shutdown: 6 PM - 6 AM (optional)
├─ Database: GP_S (General Purpose Single)
├─ Monitoring: Basic
└─ Monthly Cost: $69

Production Environment:
├─ Deployment Mode: WARM (minimum 1 replica)
├─ Database: GP_S (General Purpose Single, consider upgrade)
├─ Monitoring: Full (Application Insights + Alerts)
├─ Backups: Daily (automatic)
└─ Monthly Cost: $303

TOTAL: $441/month ($69 + $69 + $303)
```

**Annual Cost**: $5,292
**Without Optimization**: ~$7,500 (all warm) = $2,208 savings/year

---

## 🚨 Cost Warnings

### Watch Out For:

1. **Accidentally Leaving in Warm Mode**
   - Cost: $234/month extra
   - Prevention: Check deployment mode monthly
   - Alert: Set up Azure cost anomaly detection

2. **Unused Environments Still Running**
   - Cost: $69-303/month per env
   - Prevention: Document all environments, review quarterly
   - Alert: Check resource groups monthly

3. **High Database DTU Usage**
   - Cost: May trigger auto-upgrade to higher tier
   - Prevention: Monitor DTU% in Azure Portal
   - Alert: Set alert at 80% DTU usage

4. **Data Egress Charges**
   - Cost: $0.01-0.20 per GB
   - Prevention: Keep all services in same region
   - Alert: Check bandwidth costs monthly

5. **Storage Accumulation**
   - Cost: Grows over time (documents, backups)
   - Prevention: Set blob retention policies
   - Alert: Review storage growth monthly

---

## 📞 Cost Escalation

**Monthly Bill Higher Than Expected?**

1. Check Application Insights: Azure Portal → Cost Analysis
2. Identify spike: Which resource increased?
3. Investigate: 
   - Deployment mode accidentally warm?
   - New environment created?
   - Unexpected traffic increase?
4. Adjust: Return to cold, delete unused, right-size

---

## Related Documentation

- **Deployment Modes**: [docs/deployment-modes-quick-start.md](docs/deployment-modes-quick-start.md)
- **Health Checks**: [HEALTH_CHECKS.md](docs/HEALTH_CHECKS.md)
- **GitHub Actions**: [.github/workflows/deploy-cold.yml](.github/workflows/deploy-cold.yml)
- **Quick Playbook**: [OPERATIONAL_QUICK_PLAYBOOK.md](OPERATIONAL_QUICK_PLAYBOOK.md)

---

## ✅ Summary

| Item | Current State | Recommended | Savings |
|------|---------------|-------------|---------|
| **Cost Optimization** | ✅ Configured | Keep cold mode default | $234/mo per env |
| **Monitoring** | ✅ Set up | Add cost anomaly alerts | Catch overages early |
| **Deployment Flexibility** | ✅ Available | Switch warm/cold as needed | $0-234/mo |
| **Database Sizing** | ✅ Right-sized | Review quarterly | $0-100/mo |
| **Storage Management** | Partial | Set retention policies | $5-20/mo |

**Current Configuration**: ✅ Cost-optimized  
**Annual Cost (Prod + Staging + Dev)**: ~$5,292 (all cold baseline)  
**Additional for Prod Warm Mode**: +$3,636/year (if always warm)

---

**Last Updated**: 2026-12-04  
**Next Review**: Monthly cost check recommended  
**Questions?**: Check [docs/azure-advanced-deployment.md](docs/azure-advanced-deployment.md)
