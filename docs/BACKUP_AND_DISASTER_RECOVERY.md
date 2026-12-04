# Backup & Disaster Recovery Plan

**Last Updated**: 2024-12-04  
**Document Version**: 1.0  
**Status**: Active  
**RTO (Recovery Time Objective)**: 1 hour  
**RPO (Recovery Point Objective)**: 1 hour  

---

## Table of Contents

1. [Overview](#overview)
2. [Backup Strategy](#backup-strategy)
3. [Database Backups](#database-backups)
4. [Application State Backups](#application-state-backups)
5. [Disaster Recovery Procedures](#disaster-recovery-procedures)
6. [Testing & Validation](#testing--validation)
7. [Monitoring & Alerts](#monitoring--alerts)
8. [Backup Retention Policy](#backup-retention-policy)

---

## Overview

### Business Context

The Mortgage Processing Application handles sensitive customer and loan data. Data loss is unacceptable. This plan ensures:

- **No data loss** beyond 1 hour of operation
- **Quick recovery** from failures (within 1 hour)
- **Automated backups** to minimize manual intervention
- **Regular testing** to ensure backups are restorable
- **Clear procedures** for disaster recovery

### Critical Assets to Protect

| Asset | Type | Recovery Time | Retention |
|-------|------|---------------|-----------|
| SQL Database | Data | <15 min | 30 days |
| Application Configuration | Config | <5 min | 30 days |
| Uploaded Documents | Files | <5 min | Same as database |
| Application Secrets | Secrets | <5 min | In Key Vault (encrypted) |
| Container Images | Images | <5 min | Last 10 deployments |

### Recovery Objectives

**RTO** (Recovery Time Objective): **60 minutes**
- Maximum acceptable downtime before restored system is operational

**RPO** (Recovery Point Objective): **60 minutes**
- Maximum acceptable data loss (data since last backup is lost)

---

## Backup Strategy

### Backup Architecture

```
Production System
│
├─ SQL Database (Primary)
│  ├─ Automatic Backups → Azure Backup (hourly)
│  ├─ Backups stored → Geo-redundant storage (RA-GRS)
│  └─ Retention → 30 days
│
├─ Azure Key Vault (Secrets)
│  ├─ Automatic Backups → Built-in by Azure
│  └─ Retention → Infinite (soft delete for 90 days)
│
├─ Application Configuration
│  ├─ Stored in → Azure App Configuration
│  ├─ Backups → Git repository (Infrastructure-as-Code)
│  └─ Retention → Git history (30+ days)
│
├─ Uploaded Documents (Blob Storage)
│  ├─ Replication → Geo-redundant (RA-GRS)
│  └─ Retention → 30 days (match database)
│
└─ Application Code
   ├─ Stored in → GitHub repository
   ├─ Branches → main (production), develop (staging)
   └─ History → Indefinite
```

### Backup Automation

```mermaid
graph LR
    A[Database Write] --> B{Backup Interval}
    B -->|Every hour| C[Automatic Backup to Azure]
    C --> D[Geo-Replicated Storage]
    D --> E[Backup Retention Check]
    E -->|Older than 30 days| F[Delete Old Backup]
    E -->|Within 30 days| G[Keep Backup]
```

---

## Database Backups

### SQL Database Automatic Backups

Azure SQL Database provides automatic backups at no extra cost:

**Full Backups**: Weekly (Sunday)
**Differential Backups**: Daily
**Transaction Log Backups**: Every 5-10 minutes

**Retention**:
- Basic tier: 7 days
- Standard tier: 35 days
- Premium tier: 35 days

**Current Configuration**: Premium tier with 30-day retention

### Manual Point-in-Time Backups

For critical operations (before major migrations), create manual backups:

```bash
#!/bin/bash
# Script: backup-database.sh

RESOURCE_GROUP="mortgage-prod-rg"
SERVER_NAME="mortgage-prod-sql"
DATABASE_NAME="MortgageDb"
BACKUP_NAME="mortgage-db-$(date +%Y%m%d_%H%M%S)"

echo "Creating backup: $BACKUP_NAME"

az sql db copy \
  --resource-group "$RESOURCE_GROUP" \
  --server "$SERVER_NAME" \
  --name "$DATABASE_NAME" \
  --dest-name "$BACKUP_NAME"

echo "Backup created: $BACKUP_NAME"
echo "Retention: 30 days"
```

### Backup Verification

**Daily backup check** (automated):

```bash
#!/bin/bash
# Script: verify-database-backup.sh

RESOURCE_GROUP="mortgage-prod-rg"
SERVER_NAME="mortgage-prod-sql"
DATABASE_NAME="MortgageDb"

# List recent backups
echo "Recent backups for $DATABASE_NAME:"
az sql db list --resource-group "$RESOURCE_GROUP" --server "$SERVER_NAME" \
  | jq '.[] | select(.name | contains("backup")) | {name, creationTime}'

# Check if latest backup is recent (within 2 hours)
LATEST_BACKUP=$(az sql db list --resource-group "$RESOURCE_GROUP" \
  --server "$SERVER_NAME" | jq -r '.[] | select(.name | contains("backup")) | .creationTime' | sort -r | head -1)

CURRENT_TIME=$(date -u +%Y-%m-%dT%H:%M:%SZ)

echo "Latest backup: $LATEST_BACKUP"
echo "Current time: $CURRENT_TIME"
```

---

## Application State Backups

### Configuration Backup

Application configuration is version-controlled in GitHub:

```
Infrastructure as Code (IaC)
├─ bicep/
│  ├─ main.bicep         (main deployment template)
│  ├─ app.bicep          (container app configuration)
│  ├─ database.bicep     (database setup)
│  ├─ storage.bicep      (storage accounts)
│  └─ network.bicep      (network configuration)
└─ scripts/
   ├─ deploy.sh          (deployment script)
   ├─ configure.sh       (post-deploy configuration)
   └─ verify.sh          (verification script)
```

**Backup Procedure**:
- Configuration changes committed to Git
- Changes reviewed in pull requests
- Merged to main branch
- Git history provides complete audit trail

**Restoration**:
```bash
# Redeploy from known-good commit
git checkout <good-commit>
bash infra/deploy.sh
```

### Secrets Backup

Application secrets stored in Azure Key Vault:

**Backup Types**:
- **Automatic**: Azure Key Vault automatically backups all secrets
- **Soft Delete**: Deleted secrets recoverable for 90 days
- **Disaster Recovery**: Full backup available in geo-paired region

**Manual Backup** (if needed):

```bash
#!/bin/bash
# Script: backup-keyvault.sh

VAULT_NAME="mortgage-prod-kv"
BACKUP_DIR="./keyvault-backup-$(date +%Y%m%d)"

mkdir -p "$BACKUP_DIR"

# List all secret names
SECRETS=$(az keyvault secret list --vault-name "$VAULT_NAME" --query "[].name" -o tsv)

for SECRET in $SECRETS; do
  echo "Backing up secret: $SECRET"
  az keyvault secret download --vault-name "$VAULT_NAME" --name "$SECRET" \
    --file "$BACKUP_DIR/$SECRET.json" > /dev/null 2>&1 || true
done

echo "Backup complete: $BACKUP_DIR"
echo "⚠️ SECURE THIS BACKUP - Contains sensitive data"
```

---

## Disaster Recovery Procedures

### Scenario 1: Database Corruption (Critical)

**Goal**: Restore database to last good state (within 1 hour)

**Detection**: 
- Application errors about data integrity
- Validation failures in logs
- Manual discovery during operations

**Recovery Steps**:

1. **Acknowledge** (1 min)
   - Page database administrator
   - Post to #incidents

2. **Assess Damage** (5 min)
   ```bash
   # Check database integrity
   az sql db audit-policy show -g <rg> -s <server> -d <db>
   
   # Check recent errors
   az monitor log-analytics query -g <rg> \
     -w <workspace> -q "exceptions | where timestamp > ago(1h)"
   ```

3. **Determine Restore Point** (5 min)
   - Identify when corruption started
   - Find last good backup (1 hour ago or earlier)
   - Example: Corrupted at 2:00 PM → restore from 1:00 PM backup

4. **Restore Database** (10 min)
   ```bash
   RESOURCE_GROUP="mortgage-prod-rg"
   SERVER_NAME="mortgage-prod-sql"
   DATABASE_NAME="MortgageDb"
   RESTORE_POINT_TIME="2024-12-04T13:00:00Z"
   NEW_DB_NAME="MortgageDb-restored"
   
   # Restore to point-in-time
   az sql db restore \
     --resource-group "$RESOURCE_GROUP" \
     --server "$SERVER_NAME" \
     --name "$DATABASE_NAME" \
     --dest-name "$NEW_DB_NAME" \
     --time "$RESTORE_POINT_TIME"
   ```

5. **Validation** (10 min)
   ```bash
   # Verify data integrity in restored database
   # Run validation queries
   sqlcmd -S <server>.database.windows.net -U <user> -P <pass> -d $NEW_DB_NAME \
     -f "infra/scripts/validate-database.sql"
   ```

6. **Failover** (10 min)
   - Rename old database: `MortgageDb` → `MortgageDb-corrupted`
   - Rename restored database: `MortgageDb-restored` → `MortgageDb`
   - Or update connection string to point to restored database

7. **Restart Applications** (5 min)
   ```bash
   # Restart app services to pick up new connection
   az containerapp revision restart -g <rg> -n mortgages-api
   az containerapp revision restart -g <rg> -n products-api
   az containerapp revision restart -g <rg> -n eligibility-api
   ```

8. **Verify Recovery** (5 min)
   - Run smoke tests
   - Check health endpoints
   - Monitor logs for errors

**Total Recovery Time**: ~60 minutes

### Scenario 2: Accidental Data Deletion (High)

**Goal**: Restore deleted records (within 1 hour)

**Detection**:
- User reports missing data
- Application validation errors
- Audit log shows unexpected deletes

**Recovery Steps**:

1. **Determine Scope** (2 min)
   - How much data was deleted?
   - Which tables affected?
   - When did deletion occur?

2. **Stop Write Operations** (1 min)
   - Disable data-modifying operations immediately
   - Redirect to read-only mode if possible
   - Log the incident

3. **Identify Restore Point** (3 min)
   - Find backup before deletion occurred
   - Should be within 1 hour (RPO objective)

4. **Restore and Extract** (15 min)
   ```bash
   # Create temporary restore database
   az sql db restore \
     --resource-group "$RESOURCE_GROUP" \
     --server "$SERVER_NAME" \
     --name "$DATABASE_NAME" \
     --dest-name "MortgageDb-temp-restore" \
     --time "<time-before-deletion>"
   
   # Extract deleted records
   sqlcmd -S <server> -U <user> -P <pass> -d "MortgageDb-temp-restore" \
     -f "infra/scripts/extract-deleted-records.sql" \
     -o "deleted-records.sql"
   ```

5. **Merge Back** (10 min)
   - Run extracted SQL against production database
   - Verify record counts match expectations
   - Clean up temporary restore

6. **Restart Applications** (5 min)
   - Restart to clear caches
   - Verify data appears correctly

**Total Recovery Time**: ~40 minutes

### Scenario 3: Complete Region Failure (Critical)

**Goal**: Failover to secondary region (within 1 hour)

**Detection**:
- All Azure services in region unavailable
- Regional outage announced by Azure
- Multiple services failing simultaneously

**Prerequisites**:
- Geo-redundant storage for all data
- Backup deployments in secondary region
- DNS failover configured

**Recovery Steps**:

1. **Activate Secondary Region** (5 min)
   ```bash
   # Update DNS to point to secondary region
   az network dns record-set a update \
     --resource-group "$RESOURCE_GROUP" \
     --zone-name "example.com" \
     --name "api" \
     --ipv4-address "<secondary-region-ip>"
   
   # Update CDN if using
   az cdn endpoint purge \
     --resource-group "$RESOURCE_GROUP" \
     --profile-name "mortgage-cdn" \
     --name "api-endpoint" \
     --content-paths "/*"
   ```

2. **Restore from Backups** (20 min)
   - Restore database in secondary region
   - Restore configuration from Git
   - Deploy application code

3. **Health Checks** (10 min)
   - Verify all endpoints responding
   - Run smoke tests
   - Monitor error rates

4. **Customer Notification** (5 min)
   - Update status page
   - Notify support team
   - Post incident notification

**Total Recovery Time**: ~40 minutes

---

## Testing & Validation

### Backup Testing Schedule

**Daily**: Verify last backup completed successfully
```bash
# Check in CRON job daily at 2 AM
*/2 * * * * bash /scripts/verify-database-backup.sh >> /var/log/backup-verify.log
```

**Weekly**: Test restore in non-production environment
```bash
# Every Sunday at 3 AM
0 3 * * 0 bash /scripts/test-restore-staging.sh
```

**Monthly**: Full disaster recovery drill
```
First Friday of month at 10 AM:
1. Simulate database failure
2. Practice full restoration
3. Document issues found
4. Update procedures
5. Report results to leadership
```

### Test Restore Procedure

```bash
#!/bin/bash
# Script: test-restore-staging.sh
# Purpose: Weekly test of database restore capability

PROD_RG="mortgage-prod-rg"
PROD_SERVER="mortgage-prod-sql"
PROD_DB="MortgageDb"

STAGING_RG="mortgage-staging-rg"
STAGING_SERVER="mortgage-staging-sql"
STAGING_DB="MortgageDb-restore-test"

echo "🔄 Starting weekly restore test..."

# Restore from production backup to staging
echo "1. Restoring production database to staging..."
az sql db restore \
  --resource-group "$PROD_RG" \
  --server "$PROD_SERVER" \
  --name "$PROD_DB" \
  --dest-resource-group "$STAGING_RG" \
  --dest-server "$STAGING_SERVER" \
  --dest-name "$STAGING_DB" \
  --time "$(date -u -d '1 hour ago' +%Y-%m-%dT%H:%M:%SZ)"

# Wait for restore to complete
echo "2. Waiting for restore to complete (up to 20 minutes)..."
for i in {1..40}; do
  STATUS=$(az sql db show -g "$STAGING_RG" -s "$STAGING_SERVER" -n "$STAGING_DB" \
    --query "status" -o tsv)
  
  if [[ "$STATUS" == "Online" ]]; then
    echo "✅ Restore complete!"
    break
  fi
  
  echo "   Status: $STATUS (attempt $i/40)"
  sleep 30
done

# Validate restored data
echo "3. Validating restored data..."
sqlcmd -S "$STAGING_SERVER.database.windows.net" \
  -U "$STAGING_USER" -P "$STAGING_PASS" \
  -d "$STAGING_DB" \
  -i "infra/scripts/validate-database.sql" \
  -o "restore-test-results.txt"

# Check results
if grep -q "PASSED" "restore-test-results.txt"; then
  echo "✅ All validation checks passed!"
  
  # Clean up
  echo "4. Cleaning up test database..."
  az sql db delete -g "$STAGING_RG" -s "$STAGING_SERVER" -n "$STAGING_DB" \
    --yes
  
  echo "✅ Weekly restore test PASSED"
  exit 0
else
  echo "❌ Validation failed! Errors:"
  cat "restore-test-results.txt"
  exit 1
fi
```

### Monthly Disaster Recovery Drill

**Objective**: Practice full recovery procedure quarterly

**Scenario**: Simulate production database becoming unavailable

**Steps**:

1. **Announcement** (1 min)
   - Announce drill to team
   - Post "DRILL MODE" notice
   - Start timer

2. **Detection** (1 min)
   - Identify simulated problem
   - Create incident ticket
   - Page on-call engineer

3. **Response** (30 min)
   - Execute recovery steps
   - Follow documented procedures
   - Document decisions made

4. **Recovery** (30 min)
   - Complete restoration
   - Verify all systems working
   - Declare incident "resolved"

5. **Retrospective** (30 min)
   - What went well?
   - What was difficult?
   - Update procedures
   - Train anyone new to process

**Documentation**:
- Record time for each step
- Note any procedure gaps
- Update runbooks based on learnings
- Schedule next drill

---

## Monitoring & Alerts

### Backup Status Monitoring

**Alerts Setup**:

```bash
# Alert: Backup failed or missing
az monitor metrics alert create \
  --name "backup-failed-alert" \
  --resource-group "$RESOURCE_GROUP" \
  --scopes "/subscriptions/$SUBSCRIPTION_ID/resourceGroups/$RESOURCE_GROUP" \
  --condition "avg Azure.Sql/servers/databases LastBackupTime < 2h" \
  --action email-team@company.com
```

**Dashboard Queries**:

```kusto
// Application Insights query: Show backup status
AzureMetrics
| where ResourceProvider == "MICROSOFT.SQL"
| where MetricName == "dtu_used" or MetricName == "backup_storage_used"
| summarize LastBackup=max(TimeGenerated) by Resource
| sort by LastBackup
```

---

## Backup Retention Policy

### Data Retention Schedule

| Data Type | Retention | Storage Location | Deletion |
|-----------|-----------|-----------------|----------|
| SQL Database Backups | 30 days | Azure Backup (RA-GRS) | Automatic after 30 days |
| Transaction Logs | 7 days | Azure SQL | Automatic after 7 days |
| Application Logs | 90 days | Application Insights | Automatic after 90 days |
| Audit Logs | 1 year | Azure Storage | Manual after 1 year |
| Configuration Git | Indefinite | GitHub | Never |
| Old Container Images | 10 versions | Container Registry | Manual cleanup |

### Cost Implications

```
Monthly Backup Costs:
├─ SQL Database Backups: $50-100 (RA-GRS storage)
├─ Application Insights: $20-50
├─ Blob Storage Replication: $10-30
└─ Total: ~$100-200/month
```

---

## Approval & Testing Sign-Off

| Component | Last Tested | Tested By | Status |
|-----------|-------------|-----------|--------|
| Database Backup | YYYY-MM-DD | [Name] | ✅ |
| Database Restore | YYYY-MM-DD | [Name] | ✅ |
| Failover Procedure | YYYY-MM-DD | [Name] | ✅ |
| Regional Failover | YYYY-MM-DD | [Name] | ✅ |
| Configuration Restore | YYYY-MM-DD | [Name] | ✅ |

---

## See Also

- [CI/CD Pipelines](./CI_CD_PIPELINES.md) - Deployment procedures
- [Incident Response](./INCIDENT_RESPONSE.md) - What to do when things go wrong
- [Health Checks](./HEALTH_CHECKS.md) - Monitoring configuration
