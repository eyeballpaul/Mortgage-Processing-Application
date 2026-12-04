# Deployment Procedures & Runbooks

**Last Updated**: 2024-12-04  
**Document Version**: 1.0  
**Status**: Active  
**Audience**: DevOps Engineers, Platform Leads  

---

## Table of Contents

1. [Pre-Deployment Checklist](#pre-deployment-checklist)
2. [Cold Mode Deployment](#cold-mode-deployment)
3. [Warm Mode Deployment](#warm-mode-deployment)
4. [Database Migrations](#database-migrations)
5. [Configuration Updates](#configuration-updates)
6. [Post-Deployment Verification](#post-deployment-verification)
7. [Rollback Procedures](#rollback-procedures)
8. [Troubleshooting](#troubleshooting)

---

## Pre-Deployment Checklist

### Before Any Deployment

- [ ] **Code changes reviewed** in GitHub pull requests
- [ ] **All tests passing** (CI pipeline green)
- [ ] **No high-severity vulnerabilities** (NuGet scan clean)
- [ ] **Deployment plan reviewed** (bicep diff approved)
- [ ] **Team notified** in #deployments channel
- [ ] **Backup created** (if production)
- [ ] **Rollback plan documented** (which version to revert to)
- [ ] **On-call engineer available** (can respond to incidents)
- [ ] **Monitoring dashboard open** (ready to watch deployment)
- [ ] **Stakeholders notified** (if production, notify PM/support)

### Pre-Deployment Commands

```bash
# Verify you're in correct repository
pwd
# Output: /Users/.../Mortgage-Processing-Application

# Check git status
git status
# Should be: On branch main, nothing to commit

# Verify build locally
dotnet build PD.Mortgages.slnx --configuration Release
# Should: Build succeeded

# Run tests locally
dotnet test PD.Mortgages.slnx --configuration Release
# Should: All tests passed

# Verify infrastructure code
bash infra/tests/foundation-stack-test.sh
bash infra/tests/app-stack-test.sh
# Should: All tests passed
```

---

## Cold Mode Deployment

**When to Use**: Dev/staging environments, cost-sensitive scenarios, testing

**Characteristics**: 
- Scales to 0 when idle (saves 60-70% costs)
- 30-60 second cold start latency
- Not suitable for production SLAs

### Quick Reference

```bash
# Step 1: Trigger deployment from GitHub
# - Go to: https://github.com/eyeballpaul/Mortgage-Processing-Application/actions
# - Select: "Deploy in cold mode" workflow
# - Click: "Run workflow"
# - Select: Branch "main"
# - Input: Deployment reason (e.g., "Testing new feature")
# - Click: "Run workflow"

# Step 2: Monitor deployment
# - Workflow takes ~20-30 minutes
# - Watch for failures in logs
# - Check Azure portal for resource updates

# Step 3: Verify deployment
curl -s https://api.example.com/health/live
# Expected: 200 OK with health status
```

### Full Procedure

**Step 1: Prepare for Deployment** (5 min)

1. Navigate to GitHub Actions
   ```
   https://github.com/eyeballpaul/Mortgage-Processing-Application/actions/workflows/deploy-cold.yml
   ```

2. Review recent deployments
   - Check if any recent failures
   - Understand deployment history

3. Prepare notification
   - Draft message: "Deploying to [environment] - [reason]"
   - Ready to post to #deployments

**Step 2: Trigger Deployment** (2 min)

1. Click "Run workflow" button
2. Fill in parameters:
   ```
   Deployment Name: "Cold deploy to staging - testing feature X"
   ```
3. Click "Run workflow"
4. Workflow starts, check run ID (e.g., #12345)

**Step 3: Monitor Deployment** (25 min)

Watch deployment progress:

```bash
# Check workflow status
gh workflow view deploy-cold.yml --repo eyeballpaul/Mortgage-Processing-Application

# View logs for specific job
gh run view <run-id> --log --repo eyeballpaul/Mortgage-Processing-Application
```

Key stages:
1. ✅ Approval gate passed (should be instant)
2. ✅ Code checked out (1 min)
3. ✅ Infrastructure planned (2 min)
4. ✅ Docker images built (10 min)
5. ✅ Infrastructure deployed (5 min)
6. ✅ Database migrations applied (3 min)
7. ✅ Applications deployed (5 min)
8. ✅ Health checks pass (3 min)

**Common Issues**:
- **Build failed**: Check logs, fix code, retry
- **Insufficient resources**: Scale up container app, retry
- **Database migration failed**: Check schema, manual fix, retry

**Step 4: Verify Deployment** (5 min)

```bash
# Check if services are running
az containerapp list -g mortgage-staging-rg --query "[].name" -o table

# Check health endpoints
for service in mortgages-api products-api eligibility-api; do
  curl -s https://$service.example.com/health/live
  echo "$service: $?"
done

# Check application logs
az monitor log-analytics query -g mortgage-staging-rg \
  --workspace-name mortgage-workspace \
  -q "ContainerAppConsoleLogs_CL | where Time > ago(30m) | take 20"

# Run smoke tests
curl -X GET https://api.example.com/health/live -H "Accept: application/json"
```

**Step 5: Confirm Success** (1 min)

- [ ] All services returning 200 on /health/live
- [ ] No errors in application logs
- [ ] Database migrations completed successfully
- [ ] Team notified in #deployments channel

---

## Warm Mode Deployment

**When to Use**: Production deployments, always-available requirements

**Characteristics**:
- Keeps minimum 1 replica running (always available)
- Instant availability (no cold starts)
- 20-30% higher baseline costs
- Meets production SLAs

### Quick Reference

```bash
# Step 1: Verify deployment safety
# - Ensure full testing completed
# - Verify rollback procedure documented
# - Notify team and stakeholders

# Step 2: Trigger deployment
# GitHub Actions → "Deploy in warm mode" → Run workflow

# Step 3: Monitor closely
# - Watch health checks
# - Monitor for errors
# - Be ready to rollback if issues

# Step 4: Declare victory
# - Confirm stable for 15 minutes
# - Notify stakeholders
# - Close deployment ticket
```

### Full Procedure

**Step 1: Preparation (Mandatory)** (15 min)

Before deploying to production:

```bash
# 1. Verify all prerequisites
echo "✓ Code is merged to main"
echo "✓ All CI checks passed"
echo "✓ No high-severity vulnerabilities"
echo "✓ Tests running in staging (optional but recommended)"

# 2. Create backup
bash infra/scripts/backup-database.sh
# Output: Backup created: mortgage-db-20241204_173000

# 3. Document rollback procedure
echo "ROLLBACK PLAN:
If issues occur within 30 minutes:
1. Trigger GitHub workflow: Rollback
2. Select version to revert to
3. Monitor health checks
4. Verify data integrity"

# 4. Gather team
echo "Team assembled:
- Infrastructure engineer: online ✓
- Tech lead: on-call ✓
- Support team: notified ✓"
```

**Step 2: Notify Stakeholders** (2 min)

Post to channels:

```
📢 DEPLOYMENT NOTICE

Deployment Type: Production (Warm Mode)
Services: Mortgages API, Products API, Eligibility API
Expected Duration: 30-45 minutes
Impact: No customer impact expected (zero-downtime deployment)
Rollback Plan: Ready if needed

Deployment window: Starting NOW
Next update: Every 10 minutes during deployment

Watch #deployments for updates.
```

**Step 3: Trigger Deployment** (2 min)

Navigate to GitHub Actions:
```
https://github.com/eyeballpaul/Mortgage-Processing-Application/actions/workflows/deploy-warm.yml
```

Click "Run workflow":
```
Branch: main
Deployment Name: "Production warm deploy - [version/date]"
```

**Step 4: Monitor Deployment - Critical Phase** (30-45 min)

This is the most critical time. Keep close watch:

```bash
# Terminal 1: Watch workflow progress
gh run list --workflow deploy-warm.yml --limit 1 \
  --repo eyeballpaul/Mortgage-Processing-Application

# Terminal 2: Watch Azure resources
watch -n 10 "az containerapp list -g mortgage-prod-rg \
  --query '[].{name:name, state:properties.provisioningState}' -o table"

# Terminal 3: Watch health checks
watch -n 10 "curl -s https://api.example.com/health | jq '.checks'"

# Terminal 4: Watch logs for errors
watch -n 30 "az monitor log-analytics query -g mortgage-prod-rg \
  -w mortgage-prod-workspace \
  -q 'exceptions | where timestamp > ago(10m) | summarize count() by exceptionType'"
```

**Key Milestones**:

| Time | Milestone | Expected | Action |
|------|-----------|----------|--------|
| 0 min | Deployment starts | Workflow triggered | Watch logs |
| 2 min | Infrastructure planned | Bicep validated | Review plan |
| 10 min | Images built | Docker builds pass | Watch build logs |
| 15 min | Infrastructure deployed | Azure resources ready | Check portal |
| 20 min | Database migrated | Schema updates applied | Verify migrations |
| 25 min | Apps deployed | New images running | Monitor restarts |
| 30 min | Health checks pass | /health returns 200 | Verify all services |
| 35 min | Smoke tests pass | Basic functionality works | Confirm tests |
| 40 min | Stable | No errors in logs | Celebrate! 🎉 |

**Decision Points**:

1. **If infrastructure deployment fails**:
   - Review error in logs
   - Fix infrastructure issue
   - Retry deployment

2. **If database migration fails**:
   - Check migration script syntax
   - Verify schema compatibility
   - Rollback if data corruption risk

3. **If apps fail to start**:
   - Check application logs
   - Verify configuration
   - Trigger rollback if blocker

4. **If health checks fail**:
   - Wait 1-2 minutes (startup lag)
   - Check database connectivity
   - Check dependency services
   - Trigger rollback if persistent

**Step 5: Verify Production Deployment** (10 min)

After workflow completes successfully:

```bash
# 1. Health checks
curl -s https://api.example.com/health/live | jq .
# Expected: "status": "Healthy"

# 2. Database connectivity
curl -s https://api.example.com/health/ready | jq .
# Expected: "database": "Healthy"

# 3. API functionality
curl -s https://api.example.com/api/mortgages -H "Authorization: Bearer $TOKEN"
# Expected: 200 OK with mortgage data

# 4. Error rate monitoring
# Check Application Insights for error spike
# Expected: Error rate remains stable

# 5. Performance monitoring
# Check response times haven't degraded
# Expected: p95 response time < 1 second
```

**Step 6: Monitor for 30 Minutes** (30 min)

Don't leave yet! Watch for delayed issues:

```bash
# Check for gradual error increase
az monitor log-analytics query -g mortgage-prod-rg \
  -w mortgage-prod-workspace \
  -q "exceptions | where timestamp > ago(30m) | summarize count() by bin(timestamp, 1m)"

# Check resource utilization
az monitor metrics list-definitions -g mortgage-prod-rg \
  --query "[?name.value=='CpuUsagePercentage'].name.value" -o table

# Check database activity
# Normal: Queries execute normally
# Abnormal: Long-running queries, connection pool exhausted
```

**Step 7: Declare Success** (1 min)

If all systems stable for 30 minutes:

```
✅ PRODUCTION DEPLOYMENT SUCCESSFUL

Services Deployed: 5 services
Deployment Time: 40 minutes
Data Migrated: 1,247 records
Errors: 0 critical, 0 high
Performance: Normal
Status: LIVE

Team: Excellent work! Deployment is complete and stable.
Rollback: Keep on standby for 1 hour (can reverse if needed)
Next: Post-deployment review tomorrow morning
```

---

## Database Migrations

### Pre-Migration Steps

```bash
# 1. Backup current database
bash infra/scripts/backup-database.sh

# 2. Create migration script
# File: src/Migrations/Migration_YYYYMMDD_description.sql
# Content: SELECT 1; -- Minimal change first

# 3. Test migration in staging
dotnet ef database update --context ProductionDbContext \
  --configuration Release --project PD.Mortgages.Infrastructure

# 4. Verify data integrity
bash infra/scripts/validate-database.sql
```

### During Migration

**Zero-Downtime Approach**:

1. **Expand schema** (add new columns, don't remove)
2. **Deploy new code** (read from both old/new columns)
3. **Migrate data** (copy data from old to new columns)
4. **Verify data** (validate new column values)
5. **Switch reads** (new code uses new columns only)
6. **Cleanup** (remove old columns in separate deployment)

```bash
# Example migration with zero downtime
# Step 1: Add new column nullable
ALTER TABLE Mortgages ADD NewColumn NVARCHAR(100) NULL;

# Step 2: Deploy code that writes to both columns
# App now writes to old_column AND new_column

# Step 3: Migrate existing data (can be slow)
UPDATE Mortgages SET NewColumn = OldColumn WHERE NewColumn IS NULL;

# Step 4: Verify migration
SELECT COUNT(*) FROM Mortgages WHERE NewColumn IS NULL;
-- Should return 0

# Step 5: Deploy code that reads from new_column only
# App now uses new_column exclusively

# Step 6: Optional cleanup in next release
ALTER TABLE Mortgages DROP COLUMN OldColumn;
```

---

## Configuration Updates

### Updating App Configuration

```bash
# 1. Update configuration in Azure
az appconfig kv set --name mortgage-prod-config \
  --key "Authentication:Issuer" \
  --value "https://new-issuer.example.com"

# 2. Restart apps to pick up new config
az containerapp revision restart -g mortgage-prod-rg -n mortgages-api

# 3. Verify configuration applied
curl -s https://api.example.com/health | jq '.configuration'
```

### Updating Secrets

```bash
# 1. Update secret in Key Vault
az keyvault secret set --vault-name mortgage-prod-kv \
  --name "DatabasePassword" \
  --value "new-secure-password"

# 2. Restart apps (they'll reload from Key Vault)
az containerapp revision restart -g mortgage-prod-rg -n mortgages-api

# 3. Monitor for errors
az monitor log-analytics query -g mortgage-prod-rg \
  -w mortgage-prod-workspace \
  -q "exceptions | where message contains 'authentication' | take 10"
```

---

## Post-Deployment Verification

### Automated Verification

```bash
#!/bin/bash
# Script: post-deployment-verify.sh

SERVICES=("mortgages-api" "products-api" "eligibility-api")
ENVIRONMENT="prod"
WAIT_TIME=0
MAX_WAIT=300  # 5 minutes

echo "🔍 Verifying deployment..."

# Wait for health checks to pass
while [[ $WAIT_TIME -lt $MAX_WAIT ]]; do
  HEALTHY=0
  
  for service in "${SERVICES[@]}"; do
    STATUS=$(curl -s "https://$service.example.com/health/live" \
      | jq -r '.status' 2>/dev/null)
    
    if [[ "$STATUS" == "Healthy" ]]; then
      echo "✅ $service: Healthy"
      ((HEALTHY++))
    else
      echo "⏳ $service: $STATUS (waiting...)"
    fi
  done
  
  if [[ $HEALTHY -eq ${#SERVICES[@]} ]]; then
    echo "✅ All services healthy!"
    exit 0
  fi
  
  WAIT_TIME=$((WAIT_TIME + 10))
  sleep 10
done

echo "❌ Deployment verification failed"
exit 1
```

### Manual Verification Checklist

- [ ] All 5 services running (check Azure portal)
- [ ] Health endpoints return 200
- [ ] No errors in application logs (last 15 minutes)
- [ ] Database queries executing normally
- [ ] Error rate < 1% (check Application Insights)
- [ ] Response times normal (p95 < 1s)
- [ ] All dependent services reachable
- [ ] Scheduled jobs executing (if applicable)

---

## Rollback Procedures

### Quick Rollback (< 5 minutes)

If immediate rollback needed:

```bash
# Option 1: Use GitHub rollback workflow
gh workflow run rollback.yml --ref main \
  --repo eyeballpaul/Mortgage-Processing-Application \
  --field reason="Critical issue - check logs" \
  --field version_to_rollback="<previous-commit>"

# Option 2: Manual quick rollback (if workflow unavailable)
# Revert to previous Container App images
az containerapp update -g mortgage-prod-rg -n mortgages-api \
  --image "mortgage-acr.azurecr.io/mortgages-api:previous-tag"
```

### Full Rollback Procedure

1. **Trigger rollback workflow** (GitHub Actions)
2. **Approve rollback** (requires environment approval)
3. **Monitor rollback progress** (20-30 minutes)
4. **Verify restoration** (run smoke tests)
5. **Notify stakeholders** (deployment reversed)
6. **Post-incident review** (why did we need to rollback?)

**Decision criteria for rollback**:

- Critical data corruption
- Complete service failure (> 50% error rate)
- Security vulnerability discovered
- Cascading failures in dependent systems

---

## Troubleshooting

### Common Issues & Solutions

**Issue 1: "Build failed: Compilation errors"**

Symptoms: Workflow fails at build step

Solution:
```bash
# Fix locally first
dotnet build PD.Mortgages.slnx --configuration Release

# If builds locally but fails in CI:
# - Check for race conditions (clean before build)
# - Verify all dependencies installed
# - Check for platform-specific code
```

**Issue 2: "Tests failed in CI"**

Solution:
```bash
# Reproduce locally
dotnet test PD.Mortgages.slnx --configuration Release \
  --logger "console;verbosity=detailed"

# If only fails in CI:
# - Timing issue (database too slow)
# - Missing test data
# - External service timeout
# - File system permission
```

**Issue 3: "Docker build failed: exceeded timeout"**

Solution:
```bash
# Check Docker image size
docker images | grep mortgage

# If too large (>500MB):
# - Review dockerfile for bloat
# - Use multi-stage builds
# - Remove unnecessary layers

# If timeout in CI:
# - Increase timeout in GitHub Actions
# - Consider caching layers
# - Optimize dockerfile
```

**Issue 4: "Deployment stuck in 'Creating' state"**

Solution:
```bash
# Check container app status
az containerapp show -g mortgage-prod-rg -n mortgages-api \
  --query "properties.{provisioningState, deploymentProperties}" -o table

# If stuck for >10 minutes:
# - Check Azure quota (CPU/memory limits)
# - Check storage disk space
# - Restart: az containerapp revision restart ...
# - Delete and redeploy if necessary

# Request more resources
az containerapp update -g mortgage-prod-rg -n mortgages-api \
  --cpu "1.5" --memory "3Gi"
```

**Issue 5: "Health checks failing after deployment"**

Solution:
```bash
# Check application logs
az containerapp logs show -g mortgage-prod-rg \
  --name mortgages-api --follow

# Common causes:
# 1. Database connection timeout
#    → Check database is accessible
#    → Increase connection timeout

# 2. Application configuration missing
#    → Verify config in Key Vault
#    → Restart app to reload config

# 3. Dependency unavailable
#    → Check dependent service is running
#    → Increase timeout for dependency

# 4. Cold start delay
#    → Wait 1-2 minutes for warm-up
#    → Increase readiness probe timeout
```

---

## See Also

- [CI/CD Pipelines](./CI_CD_PIPELINES.md) - How workflows work
- [Incident Response](./INCIDENT_RESPONSE.md) - What to do if deployment fails
- [Backup & DR](./BACKUP_AND_DISASTER_RECOVERY.md) - Restore procedures
- [Health Checks](./HEALTH_CHECKS.md) - Monitoring configuration
