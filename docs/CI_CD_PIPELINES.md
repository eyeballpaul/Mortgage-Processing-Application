# CI/CD Pipelines & Automated Deployments

This document describes the GitHub Actions workflows used for continuous integration, testing, and deployment of the Mortgage Processing Application.

## Table of Contents

1. [CI/CD Pipeline Overview](#cicd-pipeline-overview)
2. [Build & Test Pipeline](#build--test-pipeline)
3. [Cold Deployment Pipeline](#cold-deployment-pipeline)
4. [Warm Deployment Pipeline](#warm-deployment-pipeline)
5. [Rollback Pipeline](#rollback-pipeline)
6. [Workflow Triggers & Conditions](#workflow-triggers--conditions)
7. [Deployment Approval Process](#deployment-approval-process)
8. [Troubleshooting Pipeline Issues](#troubleshooting-pipeline-issues)

---

## CI/CD Pipeline Overview

The application uses GitHub Actions to automate:

- **Build & Test**: Build the solution, run all tests, and check for vulnerabilities
- **Cold Deployment**: Scale services to 0, disable health checks (cost optimization)
- **Warm Deployment**: Keep services at minimum scale 1, enable health checks (always available)
- **Rollback**: Quickly revert to previous stable version if issues occur

### Environment Structure

```
┌─────────────────────────────────────────┐
│   GitHub Repository                     │
│   ├─ main branch                        │
│   │  ├─ Commits trigger CI              │
│   │  └─ PRs trigger CI                  │
│   └─ release/* branches                 │
│      └─ Manual workflow dispatch         │
└─────────────────────────────────────────┘
         │
         ├─ Workflow: "Build, test and security checks"
         │  └─ Runs on: push, PR, manual dispatch
         │
         ├─ Workflow: "Deploy in cold mode"
         │  └─ Runs on: manual dispatch (main branch only)
         │
         └─ Workflow: "Deploy in warm mode"
            └─ Runs on: manual dispatch (main branch only)
```

---

## Build & Test Pipeline

**File**: `.github/workflows/ci.yml`

**Name**: "Build, test and security checks"

**Triggers**:
- Push to `main` branch
- Pull requests to `main` branch
- Manual dispatch (workflow_dispatch)

### Pipeline Steps

1. **Checkout Code**
   - Fetches the repository code

2. **Setup .NET Environment**
   - Installs .NET 11.x SDK

3. **Restore Dependencies**
   - Runs `dotnet restore` to fetch NuGet packages

4. **Build Solution**
   - Runs `dotnet build` in Release configuration
   - Ensures no compilation errors

5. **Run Tests**
   - Executes all unit, integration, and E2E tests
   - **Coverage**: 330+ tests across:
     - Unit tests (business logic)
     - Integration tests (API endpoints)
     - Database tests
     - Infrastructure tests
     - Security tests
     - Performance tests
   - Failure stops the pipeline

6. **Test Deployment Scripts**
   - Validates all infrastructure-as-code scripts
   - Tests bicep templates
   - Tests deployment automation scripts
   - Verifies configuration management

7. **Vulnerability Scanning**
   - Checks for vulnerable NuGet packages
   - Runs `dotnet list package --vulnerable`
   - Fails if high-severity vulnerabilities found

8. **Dependency Review**
   - On pull requests: Reviews dependency changes
   - Flags suspicious or outdated dependencies

### Success Criteria

The pipeline passes only when:
- ✅ All code compiles without errors
- ✅ All 330+ tests pass
- ✅ No high-severity vulnerabilities detected
- ✅ All infrastructure scripts validate successfully
- ✅ No dependency issues

### Failure Notifications

When the pipeline fails:
- GitHub blocks the PR from merging
- Repository maintainers are notified
- Failed job logs are available in GitHub Actions

**View Logs**:
1. Go to GitHub Actions tab
2. Click the failed workflow
3. Click the failed job
4. Scroll to see detailed error messages

---

## Cold Deployment Pipeline

**File**: `.github/workflows/deploy-cold.yml` (create)

**Name**: "Deploy in cold mode"

**Triggers**: Manual dispatch only

**When to Use**: 
- Cost optimization (services scale to 0 when idle)
- Testing/Development deployments
- Non-critical environments

### Pipeline Steps

1. **Approval Gate**
   - Requires manual approval (must run workflow from GitHub)
   - Shows deployment details before proceeding

2. **Build Application Images**
   - Compiles all services
   - Creates Docker images
   - Pushes to Azure Container Registry

3. **Plan Infrastructure Changes**
   - Reviews bicep templates
   - Shows what will be created/modified
   - Requires review before proceeding

4. **Deploy Infrastructure (Cold Mode)**
   - Creates/updates Azure resources
   - Configures Container Apps with:
     - Minimum scale: 0 replicas
     - Maximum scale: 10 replicas
     - Scale rules: CPU-based (70% threshold)
     - Health checks: Disabled
   - Deploys database schema changes (if any)

5. **Deploy Application Services**
   - Deploys Docker images to Container Apps
   - Updates configurations
   - Runs database migrations

6. **Deployment Verification**
   - Checks if services started successfully
   - Runs smoke tests
   - Verifies database connectivity

### Cold Mode Configuration

```
SCALING_MODE=cold
MIN_REPLICAS=0
MAX_REPLICAS=10
SCALE_CPU_THRESHOLD=70
HEALTH_CHECKS_ENABLED=false
AUTO_HEALING=false
```

**Trade-offs**:
- ✅ Saves ~60-70% compute costs
- ✅ Good for dev/test environments
- ❌ 30-60 second cold start latency
- ❌ No automatic recovery from failures

---

## Warm Deployment Pipeline

**File**: `.github/workflows/deploy-warm.yml` (existing)

**Name**: "Deploy in warm mode"

**Triggers**: Manual dispatch only

**When to Use**:
- Production deployments
- Always-available services required
- SLA compliance (uptime guarantees)

### Pipeline Steps

Same as Cold Deployment, but with Warm Mode configuration.

### Warm Mode Configuration

```
SCALING_MODE=warm
MIN_REPLICAS=1
MAX_REPLICAS=10
SCALE_CPU_THRESHOLD=70
HEALTH_CHECKS_ENABLED=true
AUTO_HEALING=true
```

**Trade-offs**:
- ✅ Instant availability (no cold starts)
- ✅ Automatic recovery from failures
- ✅ Meets production SLAs
- ❌ Higher baseline costs (always at least 1 replica)

---

## Rollback Pipeline

**File**: `.github/workflows/rollback.yml` (create)

**Name**: "Rollback to previous version"

**Triggers**: Manual dispatch only

**When to Use**:
- Critical issue discovered after deployment
- Need to quickly restore previous stable version
- Incident response

### Pipeline Steps

1. **Select Target Version**
   - Lists 10 most recent successful deployments
   - User selects which version to rollback to
   - Requires confirmation

2. **Retrieve Previous Deployment Manifest**
   - Fetches the release manifest from selected deployment
   - Shows container image digests for all services

3. **Rollback Infrastructure** (if needed)
   - Reverts infrastructure changes if applicable
   - Typically not needed for application-only rollbacks

4. **Rollback Application Services**
   - Updates Container Apps to use previous image digests
   - Container Apps pulls old images from registry
   - Gradually replaces running instances

5. **Health Checks & Verification**
   - Monitors deployment progress
   - Verifies services are healthy
   - Runs smoke tests

6. **Notification**
   - Notifies team of rollback completion
   - Logs rollback reason in incident tracker

### Rollback Time Estimate

- **Detection to Approval**: 5-10 minutes
- **Actual Rollback Execution**: 2-5 minutes
- **Verification**: 2-3 minutes
- **Total RTO (Recovery Time Objective)**: ~15-20 minutes

---

## Workflow Triggers & Conditions

### Trigger Matrix

| Event | Branch | Workflow | Action |
|-------|--------|----------|--------|
| Push | main | CI Build, Test | Automatic |
| PR | main | CI Build, Test | Automatic |
| Manual | main | Deploy Cold/Warm | Requires dispatch |
| Manual | any | Rollback | Requires dispatch |

### Environment Variables

Each workflow uses GitHub Variables for:

```yaml
AZURE_CLIENT_ID: Azure service principal client ID
AZURE_TENANT_ID: Azure tenant ID
AZURE_SUBSCRIPTION_ID: Azure subscription ID
AZURE_RESOURCE_GROUP: Target resource group
AZURE_CONTAINER_REGISTRY: Container registry name
```

**Configure in GitHub**:
1. Settings → Secrets and variables → Actions
2. Click "New repository variable"
3. Add variables for your environment

### Concurrency Control

- Only one deployment can run at a time
- Prevents race conditions
- Other deployments are queued or cancelled based on configuration

---

## Deployment Approval Process

### For Pull Requests

1. **Developer** creates PR with changes
2. **CI Pipeline** runs automatically
3. **Code Review** by maintainer
4. **Approval** required before merge
5. **Merge to main** after approval
6. **Deployment** can be triggered manually

### For Production Deployments

1. **Build & Test** passes (required)
2. **Manual Dispatch** initiated by authorized user
3. **Deployment Plan Review** (shows what will change)
4. **Infrastructure Approval** required
5. **Actual Deployment** proceeds
6. **Post-Deployment Verification** runs automatically

### Manual Dispatch Procedure

To trigger a deployment:

1. **Go to GitHub Actions tab**
2. **Select workflow** (e.g., "Deploy in warm mode")
3. **Click "Run workflow"**
4. **Select branch** (usually main)
5. **Click "Run workflow"**
6. **Monitor** workflow execution
7. **Review logs** if any step fails

---

## Troubleshooting Pipeline Issues

### Build Failure: "Compilation errors"

**Symptoms**: Pipeline fails at Build step

**Troubleshooting**:
1. Check build output in GitHub Actions logs
2. Look for error messages (e.g., "cannot find type X")
3. Common causes:
   - Missing NuGet package
   - Syntax error in code
   - Breaking change in dependency

**Solution**:
1. Run `dotnet build` locally to reproduce
2. Fix compilation errors
3. Commit and push
4. Pipeline will retry automatically

### Test Failure: "Tests failed"

**Symptoms**: Build succeeds but tests fail

**Troubleshooting**:
1. Check which test failed in logs
2. Run locally: `dotnet test`
3. Common causes:
   - Database connectivity
   - External service unavailable
   - Timing-related issue (flaky test)
   - Logic error in code

**Solution**:
1. Reproduce locally with: `dotnet test --logger "console;verbosity=detailed"`
2. Debug and fix
3. Add `[Retry]` attribute if test is flaky but code is correct
4. Commit and push

### Vulnerability Scan Failure: "High-severity packages detected"

**Symptoms**: Pipeline fails at vulnerability check

**Troubleshooting**:
1. Check which package is vulnerable
2. Run locally: `dotnet list package --vulnerable`
3. Find newer version that fixes vulnerability

**Solution**:
1. Update package version: `dotnet package update <package-name>`
2. Run tests to ensure compatibility
3. Commit and push
4. Pipeline will pass on retry

### Deployment Failure: "Azure authentication failed"

**Symptoms**: Deploy step fails during "Sign in to Azure"

**Troubleshooting**:
1. Check Azure credentials are configured
2. Verify subscription has available resources
3. Check service principal permissions

**Solution**:
1. Update GitHub Variables with correct Azure credentials
2. Run deployment again
3. If error persists, check Azure portal for resource limits

### Deployment Timeout: "Deployment did not complete within timeout"

**Symptoms**: Deploy step runs longer than 30 minutes

**Troubleshooting**:
1. Check Azure portal for deployment status
2. Look for stuck processes
3. Check resource scaling

**Solution**:
1. Cancel workflow and check Azure resources
2. If infrastructure is stuck, manually rollback or fix
3. Run deployment again
4. Increase timeout if consistently slow

### Health Check Failure: "Deployment failed health checks"

**Symptoms**: Deployment succeeds but services show Unhealthy

**Troubleshooting**:
1. Check health endpoint: `curl https://api.example.com/health`
2. Verify database connectivity
3. Check application logs in Application Insights

**Solution**:
1. Trigger rollback to previous version
2. Investigate health check failures
3. Fix application issues
4. Run deployment again

---

## Best Practices

### For CI Pipeline

1. **Keep tests fast**: Target <10 minutes for full test suite
2. **Fail fast**: Report first failure immediately
3. **Clear logs**: Use meaningful step names and log messages
4. **Artifact storage**: Keep build artifacts for debugging

### For Deployment Pipeline

1. **Require approval**: Always require manual approval before production changes
2. **Plan before deploy**: Show infrastructure plan and require review
3. **Test rollback**: Regularly test rollback procedure
4. **Monitor after deploy**: Watch health checks and logs for 5 minutes

### For Troubleshooting

1. **Check logs first**: 90% of issues visible in logs
2. **Reproduce locally**: Run same commands locally to narrow scope
3. **Use artifacts**: Download build logs and manifests for detailed analysis
4. **Keep history**: Review past deployments to find patterns

---

## Useful GitHub Actions Commands

### View Workflow Runs

```bash
gh workflow list
gh run list --workflow ci.yml
gh run view <run-id>
gh run view <run-id> --log
```

### Manually Trigger Workflow

```bash
gh workflow run deploy-warm.yml --ref main
```

### Download Artifacts

```bash
gh run download <run-id> --name release-manifest-1
```

### View Logs for Specific Job

```bash
gh run view <run-id> --job <job-id>
```

---

## See Also

- [AZURE_DEPLOYMENT.md](./AZURE_DEPLOYMENT.md) - Infrastructure deployment guide
- [WARM_DEPLOYMENT_QUICKREF.md](./WARM_DEPLOYMENT_QUICKREF.md) - Quick reference for warm deployments
- [HEALTH_CHECKS.md](./HEALTH_CHECKS.md) - Health check configuration
- [INCIDENT_RESPONSE.md](./INCIDENT_RESPONSE.md) - What to do when things break
