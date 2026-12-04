# Incident Response Plan

**Last Updated**: 2024-12-04  
**Document Version**: 1.0  
**Status**: Active

---

## Table of Contents

1. [Quick Response Checklist](#quick-response-checklist)
2. [Incident Classification](#incident-classification)
3. [Escalation Matrix](#escalation-matrix)
4. [Response Procedures](#response-procedures)
5. [Communication Plan](#communication-plan)
6. [Post-Incident Review](#post-incident-review)
7. [On-Call Procedures](#on-call-procedures)
8. [Useful Resources](#useful-resources)

---

## Quick Response Checklist

**When an incident is detected:**

- [ ] **Page on-call engineer** (see escalation matrix)
- [ ] **Assess severity** (critical/high/medium/low)
- [ ] **Post to incident channel**: #incidents
- [ ] **Create incident ticket**: JIRA/Azure DevOps
- [ ] **Gather initial facts**: What? When? Who? Impact?
- [ ] **Identify lead responder**: Usually infrastructure engineer
- [ ] **Begin response**: Follow procedure for incident type
- [ ] **Document timeline**: Every action with timestamp
- [ ] **Keep stakeholders updated**: Every 15 minutes (critical incidents)
- [ ] **Monitor for stabilization**: Watch logs and metrics
- [ ] **Confirm resolution**: Verify all systems healthy
- [ ] **Schedule postmortem**: Within 24 hours
- [ ] **Close incident ticket**: With postmortem link

**Time Target**: First responder online within 5-15 minutes

---

## Incident Classification

### Severity Levels

#### 🔴 **Critical (P1)** - Page Someone Now

**Definition**: Production services are completely down or severely degraded, impacting all users

**Examples**:
- APIs returning 500 errors for all requests
- Database is inaccessible
- All Container Apps replicas crashed
- Authentication/authorization completely broken
- Data corruption or loss occurring

**Response Time**: 5-15 minutes to first responder

**Escalation**: Page on-call engineer + infrastructure lead

**Decision Authority**: Tech lead or above can authorize rollback

#### 🟠 **High (P2)** - Page Within 30 Minutes

**Definition**: Major features unavailable or significantly degraded, affecting multiple users or critical operations

**Examples**:
- Specific API endpoint returning errors
- 50%+ of requests failing
- Significant performance degradation (>5s response time)
- Database performance severely impacted
- Payment processing failures (critical for mortgage operations)

**Response Time**: 30-60 minutes to first responder

**Escalation**: On-call engineer + manager

**Decision Authority**: On-call engineer with manager consultation

#### 🟡 **Medium (P3)** - Non-Urgent

**Definition**: Limited impact, some users affected, service still operational but degraded

**Examples**:
- Single feature not working (e.g., document upload)
- Performance impact on non-critical functionality
- Intermittent errors affecting <10% of requests
- One service slow but other services normal

**Response Time**: Business hours response (1-4 hours)

**Escalation**: Support team escalates to engineering

**Decision Authority**: Senior engineer can decide response approach

#### 🟢 **Low (P4)** - Backlog Item

**Definition**: Cosmetic issues, no functional impact, can wait for regular development cycles

**Examples**:
- UI display issue
- Error message wording
- Minor documentation update
- Performance improvement opportunity

**Response Time**: Next sprint or regular maintenance window

**Escalation**: None required

**Decision Authority**: Engineering team in sprint planning

---

## Escalation Matrix

### Who to Page (On-Call Rotation)

```
CRITICAL/HIGH SEVERITY (P1/P2):
├─ Page Primary On-Call Engineer
│  ├─ Check on-call schedule: https://pagerduty.example.com
│  ├─ SMS/Phone call if urgent
│  └─ Wait time: 5-15 minutes
│
├─ If no response in 15 minutes → Page Secondary Engineer
│
├─ If still escalating → Page Tech Lead
│  └─ Wait time: 15-30 minutes
│
└─ If service still down → Page VP Engineering
   └─ Full incident command established
```

### Contact Information Template

| Role | Name | Email | Phone | On-Call | Status |
|------|------|-------|-------|---------|--------|
| Infrastructure Lead | [Name] | [email] | [phone] | Rotating | Active |
| Primary On-Call | [Current] | [email] | [phone] | This week | Active |
| Secondary On-Call | [Current] | [email] | [phone] | This week | Standby |
| Tech Lead | [Name] | [email] | [phone] | Varies | On-demand |
| Manager | [Name] | [email] | [phone] | Varies | On-demand |

**Note**: Update this table in your actual incident response plan with real names/contacts.

### Communication Channels

```
Incident Detection
│
├─ Immediate: Page on-call engineer
├─ Parallel: Post to #incidents Slack channel
├─ Parallel: Create ticket in incident tracking system
│
└─ Every 15 minutes: Update all channels with status
```

---

## Response Procedures

### Procedure 1: API Service Down (P1)

**Goal**: Restore service availability within 15 minutes

**Steps**:

1. **Acknowledge Alert** (1 min)
   - Confirm you've received the page
   - Post "acknowledged" in incident channel

2. **Assess Situation** (2 min)
   - Check if all APIs down or just one?
   - Check error type: 500? Timeout? Connection refused?
   - Is database responding?
   - Check Container Apps status in Azure portal

3. **Quick Fixes to Try** (3 min)
   ```bash
   # Check container status
   az containerapp show -g <resource-group> -n mortgages-api
   
   # Check recent logs
   az monitor log-analytics query -g <resource-group> \
     --workspace-name <workspace> \
     -q "ContainerAppConsoleLogs_CL | where Time > ago(10m)" \
     --top 50
   ```

4. **Decision Point**:
   - **If simple fix** (e.g., memory exhausted): Restart container
   - **If unclear**: Trigger rollback immediately
   - **If infrastructure issue**: Contact Azure support

5. **Execute Chosen Action**:
   - **To Rollback**: Go to Actions → Rollback workflow → Run workflow
   - **To Restart**: 
     ```bash
     az containerapp revision restart -g <resource-group> -n mortgages-api
     ```
   - **To Scale**: 
     ```bash
     az containerapp update -g <resource-group> -n mortgages-api \
       --min-replicas 2 --max-replicas 10
     ```

6. **Monitor Recovery** (10 min)
   - Watch health checks start returning 200
   - Tail logs for errors
   - Verify API endpoints responding
   - Run smoke tests

7. **Confirm Resolution**
   - APIs stable for 5 minutes
   - No new errors appearing
   - Declare incident resolved

### Procedure 2: Database Connection Issues (P1)

**Goal**: Restore database connectivity within 15 minutes

**Steps**:

1. **Acknowledge and Assess** (2 min)
   ```bash
   # Test database connectivity
   sqlcmd -S <server>.database.windows.net -U <user> -P <pass> -d <database> \
     -Q "SELECT 1 AS test"
   ```

2. **Check Database Status**:
   - Azure Portal → SQL Database → Overview
   - Look for: Status, DTU usage, connection count
   - Is it in maintenance mode? Check "Activity" log

3. **Quick Fixes**:
   - **If DTU maxed out**: Scale up database temporarily
     ```bash
     az sql db update -g <resource-group> -s <server> -n <database> \
       --service-objective S4
     ```
   - **If connection issues**: Check firewall rules
     ```bash
     az sql server firewall-rule list -g <resource-group> -s <server>
     ```
   - **If slow queries**: Check query plan in Query Editor

4. **If Issue Persists**:
   - Trigger rollback to previous version
   - Contact Azure support (Priority: Critical)
   - Document error messages for investigation

### Procedure 3: Performance Degradation (P2)

**Goal**: Identify and resolve performance issues within 1 hour

**Steps**:

1. **Gather Performance Data**:
   ```bash
   # Check response times
   az monitor metrics list -g <resource-group> \
     --resource-type Microsoft.App/containerApps \
     --metric-name RoundtripTime
   
   # Check error rate
   az monitor metrics list -g <resource-group> \
     --metric-name FailureCount
   ```

2. **Identify Bottleneck**:
   - Is it CPU bound? (CPU > 80%)
   - Is it memory bound? (Memory > 85%)
   - Is it database bound? (High query time)
   - Is it external service? (Dependency timeout)

3. **Take Action**:
   - **If CPU high**: Scale to more replicas
   - **If memory high**: Identify memory leak in logs, consider restart
   - **If database slow**: Check query plans, disable inefficient background jobs
   - **If external service slow**: Increase timeout, bypass cache, retry with backoff

4. **Monitor**:
   - Watch metrics for 15 minutes
   - Verify metrics return to normal

### Procedure 4: Unexpected Error Spike (P2/P3)

**Goal**: Identify error root cause and mitigate within 30 minutes

**Steps**:

1. **Query Application Insights**:
   ```
   exceptions
   | where timestamp > ago(30m)
   | summarize count() by exceptionType
   | order by count_ desc
   ```

2. **Identify Changed Component**:
   - Look at recent deployments (last 24 hours)
   - Find what changed in that time
   - Check git commit log

3. **Options**:
   - **If minor bug**: Deploy quick fix immediately
   - **If serious issue**: Trigger rollback first, then fix
   - **If unclear**: Rollback to be safe

4. **Prevention**:
   - Add better validation
   - Add more unit tests
   - Add monitoring for this error type

---

## Communication Plan

### Incident Channel Posts

**When incident starts** (within 2 minutes):

```
🚨 INCIDENT DETECTED

Type: API Service Down
Severity: P1 (Critical)
Status: Investigating
Responder: @engineer-name

Affected Services: Mortgages API, Products API
Impact: All users unable to access the system

Action: Investigating root cause, will update in 10 minutes
```

**Every 15 minutes** (for P1) or **every 30 minutes** (for P2):

```
🔄 STATUS UPDATE - 10:45 AM

Investigation: Found memory leak in newest deployment
Action: Rolling back to previous version
ETA to Resolution: 10 minutes
```

**When resolved**:

```
✅ INCIDENT RESOLVED - 11:00 AM

Root Cause: Memory leak in new logging code
Resolution: Rolled back to previous version
Status: All services operational
Impact Duration: 20 minutes

Postmortem: Scheduled for tomorrow at 2 PM
More Details: [Link to Jira ticket]
```

### Stakeholder Updates

For **P1/P2 incidents** affecting customers, also notify:

- **Customer Success team**: Send email with status
- **Executives**: Brief on impact and ETA to fix
- **Support team**: Provide response template for customer inquiries

---

## Post-Incident Review

### Postmortem Meeting

**Timing**: Within 24 hours of incident resolution

**Duration**: 30-45 minutes

**Attendees**:
- Incident responder (primary)
- System owner (engineer responsible for component)
- Manager or team lead
- Optional: other engineers interested in learning

### Postmortem Template

```markdown
# Incident Postmortem: [Brief Description]

**Date**: YYYY-MM-DD  
**Incident Duration**: XX minutes (HH:MM - HH:MM)  
**Severity**: P1/P2/P3  
**Author**: [Name]

## Summary

One paragraph describing what happened from customer perspective.

## Timeline

| Time | Event |
|------|-------|
| 10:30 | Alert fired: API returning 500 errors |
| 10:32 | On-call engineer paged |
| 10:40 | Identified memory leak in new deployment |
| 10:45 | Triggered rollback |
| 10:55 | Service restored, all checks passing |

## Root Cause Analysis

**What happened**: [Technical description]

**Why did it happen**: [Root cause]

**Why wasn't it caught earlier**:
- Missing test case? 
- Insufficient load testing?
- Inadequate monitoring?

## Impact

- **Users Affected**: ~[number]%
- **Duration**: [X] minutes
- **Financial Impact**: [estimate if applicable]
- **Reputation Impact**: [describe]

## Resolution

**Short-term fix**: What was done to stop the bleeding (rollback, restart, scale)

**Long-term fix**: What changes are needed to prevent recurrence

## Action Items

| Action | Owner | Due Date | Status |
|--------|-------|----------|--------|
| Add memory usage test | @dev-name | YYYY-MM-DD | Pending |
| Increase monitoring alert threshold | @ops-name | YYYY-MM-DD | Pending |
| Update runbook | @team-lead | YYYY-MM-DD | Pending |

## Lessons Learned

**What went well**:
- Quick detection
- Fast response time
- Good communication

**What could improve**:
- Better load testing before deployment
- More granular monitoring
- Faster access to logs

## Prevention

Changes made to prevent similar incidents:
1. Added load test scenario for high concurrency
2. Added memory limit alert at 80% threshold
3. Added automatic rollback trigger for >10% error rate
```

---

## On-Call Procedures

### During On-Call Week

**Before**: 
- Check calendar: You're on-call starting Friday 5 PM
- Charge phone, keep nearby
- Ensure laptop is accessible
- Brief yourself on recent deployments and known issues

**During**:
- Respond to pages/alerts within 15 minutes
- Keep phone on and notifications enabled
- Monitor #incidents channel regularly
- Document actions in incident tickets
- Handoff to next on-call engineer at end of week

**After**:
- Debrief with incoming on-call engineer
- Share context of any ongoing issues
- Update runbooks with lessons learned

### On-Call Tools Setup

```bash
# Install pagerduty CLI
brew install pagerduty-cli

# Configure your profile
pd account list

# Get on-call schedule
pd user on-call --schedule-id <your-schedule-id>

# Alert rules you should know
# - CPU > 80% for 5 minutes
# - Error rate > 5% for 2 minutes
# - Response time > 5 seconds (p95) for 5 minutes
# - Database connection pool exhausted
# - Deployment failure
```

### Off-Call Responsibilities

For engineers **not on-call**, still monitor:
- #incidents channel
- Major alerts (P1 only paged to on-call)
- Help on-call engineer if they ask for backup

---

## Useful Resources

### Quick Links

- [Azure Portal](https://portal.azure.com) - Resource monitoring
- [Application Insights](https://portal.azure.com/#browse/microsoft.insights%2Fcomponents) - Log analysis
- [GitHub Actions](https://github.com/eyeballpaul/Mortgage-Processing-Application/actions) - Deployment workflows
- [On-Call Schedule](https://pagerduty.example.com) - Who's on-call now
- [Incident Tracking](https://jira.example.com/projects/OPS) - Incident tickets

### Commands Reference

```bash
# Check service status
kubectl get pods -n production  # If using Kubernetes
az containerapp list -g <resource-group>  # If using Container Apps

# View logs
az monitor log-analytics query --workspace-name <name> -q "..."

# Restart service
az containerapp revision restart -g <resource-group> -n <service>

# Trigger rollback
gh workflow run rollback.yml --ref main \
  --field reason="Critical issue" \
  --field version_to_rollback="<commit>"
```

### Documentation

- [CI/CD Pipelines](../CI_CD_PIPELINES.md) - How to deploy
- [Health Checks](../HEALTH_CHECKS.md) - Monitoring guide
- [Logging & Monitoring](../LOGGING_AND_MONITORING.md) - Log query examples
- [Deployment Guide](../AZURE_DEPLOYMENT.md) - Infrastructure details

---

## Approval & Review

| Role | Name | Signature | Date |
|------|------|-----------|------|
| Author | [Name] | | 2024-12-04 |
| Reviewed by | [Tech Lead] | | YYYY-MM-DD |
| Approved by | [Manager] | | YYYY-MM-DD |

---

## Version History

| Version | Date | Changes | Author |
|---------|------|---------|--------|
| 1.0 | 2024-12-04 | Initial creation | [Name] |
