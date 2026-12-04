# Operational Quick Playbook

**For**: On-Call Engineers & DevOps  
**Updated**: December 4, 2026  
**Time to Read**: 5 minutes  
**When to Use**: During production incidents or operational tasks

> **Quick Links**: [INCIDENT_RESPONSE.md](docs/INCIDENT_RESPONSE.md) for detailed procedures | [LOGGING_AND_MONITORING.md](docs/LOGGING_AND_MONITORING.md) for monitoring | [STATUS](EXECUTIVE_STATUS_REPORT.md) for current state

---

## 🚨 QUICK INCIDENT DECISION TREE

```
START HERE DURING INCIDENT
↓
Is the app completely down? → YES → Jump to "APP DOWN" below
↓ NO
Is response time very slow? → YES → Jump to "HIGH LATENCY" below
↓ NO
Is a service returning errors? → YES → Jump to "SERVICE ERRORS" below
↓ NO
Are health checks failing? → YES → Jump to "HEALTH CHECK FAILURES" below
↓ NO
Incident type unclear? → Check Application Insights Exceptions tab
```

---

## 🔴 CRITICAL INCIDENTS

### APP DOWN (No Response / Timeouts)

**Symptom**: App not responding, connection refused, timeouts

**60-Second Fix**:
```bash
# 1. Check if container is running
az containerapp show --name mortgage-api -g RESOURCE_GROUP \
  --query 'properties.template.scale' -o json

# 2. Check replica count (should be ≥1 in warm mode, 0+ in cold)
az containerapp show --name mortgage-api -g RESOURCE_GROUP \
  --query 'properties.template.containers[0].resources'

# 3. Check app logs for startup errors
az containerapp logs show --name mortgage-api -g RESOURCE_GROUP --tail 50

# 4. If 0 replicas in warm mode: Restart app
az containerapp update --name mortgage-api -g RESOURCE_GROUP \
  --image mortgagedemoxxx.azurecr.io/mortgages-api:latest
```

**If Still Down**:
1. Check Application Insights: Failures tab → Sort by count
2. Check Azure SQL status: `az sql server show -g RESOURCE_GROUP`
3. See: [INCIDENT_RESPONSE.md](docs/INCIDENT_RESPONSE.md#application-outage)

---

### HIGH LATENCY (Slow Responses, 5-10+ Seconds)

**Symptom**: App responds but very slowly

**60-Second Fix**:
```bash
# 1. Check if in cold mode (expected 5-15s startup)
az containerapp show --name mortgage-api -g RESOURCE_GROUP \
  --query 'properties.template.scale.minReplicas' -o tsv
# If 0: This is cold start - expected! Try again or switch to warm mode

# 2. Check database connection time
# In Application Insights → Performance tab:
# Look for SQL query duration (should be <1 second)

# 3. Check if memory/CPU exhausted
az containerapp show --name mortgage-api -g RESOURCE_GROUP \
  --query 'properties.template.containers[0].resources'

# 4. Check if traffic spike caused auto-scaling delay
# In Application Insights → Requests chart
# Look for spike in traffic at time of incident
```

**If Persistent**:
1. Scale up: Switch to warm mode → `az deployment group create ... --parameters deploymentMode='warm'`
2. See: [INCIDENT_RESPONSE.md](docs/INCIDENT_RESPONSE.md#performance-degradation)

---

### SERVICE ERRORS (500s / 503s)

**Symptom**: App returning errors (500, 503)

**60-Second Fix**:
```bash
# 1. Check health endpoints
curl https://mortgage-api.azurecontainerapps.io/health/ready
curl https://mortgage-api.azurecontainerapps.io/health/live
# If non-200: App not healthy

# 2. Check app logs for exceptions
az containerapp logs show --name mortgage-api -g RESOURCE_GROUP --tail 100 | grep -i error

# 3. Check dependent services (SQL, Products API, Eligibility API)
# In Application Insights → Dependencies tab
# Look for failed calls to other services

# 4. If database error: Check SQL connectivity
az sql db show --name mortgage -g RESOURCE_GROUP --server SQL_SERVER --query 'properties'
```

**If Persistent**:
1. Restart affected service: `az containerapp restart --name mortgage-api -g RESOURCE_GROUP`
2. See: [INCIDENT_RESPONSE.md](docs/INCIDENT_RESPONSE.md#service-errors)

---

## 🟡 HEALTH & MONITORING

### HEALTH CHECK FAILURES (Only in Warm Mode)

**Symptom**: "Health check failing" in Azure Portal, repeated restarts

**30-Second Fix**:
```bash
# 1. Check health endpoints respond
curl -v https://mortgage-api.azurecontainerapps.io/health/ready
# Should return 200 OK with JSON response

# 2. Check database connectivity
az sql db show --name mortgage -g RESOURCE_GROUP --server SQL_SERVER

# 3. Check app can reach dependent services (Products, Eligibility)
# In Application Insights → Exceptions tab
# Look for connection errors

# 4. If database connection is issue:
# Verify connection string is correct
# Check SQL firewall rules allow Container App
```

**If Persistent**:
1. Check detailed health response: `curl https://mortgage-api.../health -v`
2. See: [HEALTH_CHECKS.md](docs/HEALTH_CHECKS.md)

---

## 📊 SCALING & PERFORMANCE

### SCALE UP FOR TRAFFIC SPIKE

**When**: Traffic spike detected, response times increasing

**Solution** (3 minutes):
```bash
# Option 1: Use GitHub Actions (recommended)
# 1. Go to GitHub Actions → "Deploy in Warm Mode"
# 2. Select: environment='prod', action='warm'
# 3. Click "Run workflow"
# 4. Wait 3-5 minutes for deployment

# Option 2: Azure CLI (immediate)
az deployment group create \
  --name "emergency-scale-up-$(date +%s)" \
  --resource-group "mortgage-prod-rg" \
  --template-file infra/main.bicep \
  --parameters infra/warm-deployment.bicepparam \
  --parameters maxReplicas=10 deploymentMode='warm'
```

**Result**: minReplicas goes from 0 to 1, maxReplicas increases → app scales automatically

---

### SCALE DOWN TO SAVE COSTS

**When**: Traffic return to normal, want to reduce costs

**Solution** (3 minutes):
```bash
# Option 1: Use GitHub Actions (recommended)
# 1. Go to GitHub Actions → "Deploy in cold mode"
# 2. Click "Run workflow"
# 3. Wait 3-5 minutes for deployment

# Option 2: Azure CLI
az deployment group create \
  --name "cost-optimization-$(date +%s)" \
  --resource-group "mortgage-prod-rg" \
  --template-file infra/main.bicep \
  --parameters infra/example.bicepparam \
  --parameters deploymentMode='cold'
```

**Result**: minReplicas goes from 1 to 0 → saves ~$155/month per environment

---

## 🗄️ DATABASE OPERATIONS

### DATABASE CONNECTION ERRORS

**Symptom**: "Cannot connect to SQL database"

**Quick Fix**:
```bash
# 1. Check SQL server is running
az sql server show -g RESOURCE_GROUP -n SQL_SERVER

# 2. Check database exists and is online
az sql db show -g RESOURCE_GROUP --server SQL_SERVER -n mortgage

# 3. Check App Service can reach SQL
# Verify firewall allows Container App IP:
az sql server firewall-rule list -g RESOURCE_GROUP --server SQL_SERVER

# 4. Test connection with sqlcmd (if available)
sqlcmd -S SQL_SERVER.database.windows.net -d mortgage \
  -U sqladmin -P PASSWORD -Q "SELECT 1"
```

**If Still Failing**:
See [INCIDENT_RESPONSE.md](docs/INCIDENT_RESPONSE.md#database-connection-failure)

---

### DATABASE PERFORMANCE (SLOW QUERIES)

**Symptom**: Specific requests slow, others fast

**Quick Analysis**:
```bash
# 1. Check SQL query performance in Application Insights
# Portal → Application Insights → Performance → Database calls
# Sort by duration, find slow queries

# 2. Query specific table stats
az sql db show --name mortgage -g RESOURCE_GROUP --server SQL_SERVER \
  --query 'properties.status'

# 3. Check SQL DTU usage (CPU/Memory)
az monitor metrics list --resource /subscriptions/.../mortgage \
  --metric dtu_consumption_percent --start-time 2026-12-04T22:00:00Z
```

**If >90% DTU**: Escalate to DBA or upgrade SQL tier

---

## 🔄 DEPLOYMENT & ROLLBACK

### QUICK ROLLBACK (If Deployment Breaks Production)

**When**: Just deployed and something is broken

**30-Second Rollback**:
```bash
# Option 1: Use GitHub Actions rollback workflow
# 1. Go to GitHub Actions → "Rollback"
# 2. Select commit hash of last known good version
# 3. Click "Run workflow"

# Option 2: Restart without code change
az containerapp restart --name mortgage-api -g RESOURCE_GROUP

# Option 3: Redeploy previous image
az containerapp update --name mortgage-api -g RESOURCE_GROUP \
  --image mortgagedemoxxx.azurecr.io/mortgages-api:PREVIOUS_TAG
```

**See**: [INCIDENT_RESPONSE.md](docs/INCIDENT_RESPONSE.md#deployment-failure)

---

## 📋 COMMON TASKS (Less Than 2 Hours)

| Task | Command | Time |
|------|---------|------|
| **Check status** | `az containerapp show ... --query 'properties.template.scale'` | 1 min |
| **View logs** | `az containerapp logs show ... --tail 50` | 2 min |
| **Restart app** | `az containerapp restart --name X -g RG` | 2 min |
| **Switch to warm** | Use GitHub Action "Deploy in Warm Mode" | 3-5 min |
| **Switch to cold** | Use GitHub Action "Deploy in cold mode" | 3-5 min |
| **Check health** | `curl /health/ready`, `/health/live` | 1 min |
| **View alerts** | Azure Portal → Alert rules → Triggered | 2 min |
| **Check SQL** | `az sql db show ...` | 2 min |

---

## 🔗 QUICK REFERENCE LINKS

**During an Incident**:
1. **Detailed Steps**: [INCIDENT_RESPONSE.md](docs/INCIDENT_RESPONSE.md)
2. **Health Checks**: [HEALTH_CHECKS.md](docs/HEALTH_CHECKS.md)
3. **Monitoring**: [LOGGING_AND_MONITORING.md](docs/LOGGING_AND_MONITORING.md)
4. **Deployment**: [DEPLOYMENT_PROCEDURES.md](docs/DEPLOYMENT_PROCEDURES.md)

**Non-Incident Tasks**:
1. **Cost Management**: [COST_MANAGEMENT_GUIDE.md](./COST_MANAGEMENT_GUIDE.md)
2. **Scaling**: [deployment-modes-quick-start.md](docs/deployment-modes-quick-start.md)
3. **APIs**: [API_DOCUMENTATION.md](docs/API_DOCUMENTATION.md)

---

## ⚡ EMERGENCY CONTACTS

| Issue | Contact | Channel |
|-------|---------|---------|
| **Critical Production Outage** | On-Call Manager | Slack/PagerDuty |
| **Security Incident** | Security Team | security@company.com |
| **Data Loss/Corruption** | DBA Team | Slack/Critical |
| **Cost Spike** | Finance Alert | Azure Cost Management |

---

## 📞 ESCALATION PATH

```
Issue Severity?
├── Can't connect to app? → Restart container (try immediately)
├── Database error? → Check SQL connectivity → Contact DBA
├── Code error? → Check logs → Consider rollback
├── Traffic spike? → Scale up to warm mode (immediate)
└── Unknown? → Check Application Insights → Escalate to tech lead
```

---

**Last Updated**: 2026-12-04  
**Next Review**: Monthly or after major incidents  
**Maintainer**: DevOps Team

For detailed procedures, see [INCIDENT_RESPONSE.md](docs/INCIDENT_RESPONSE.md)
