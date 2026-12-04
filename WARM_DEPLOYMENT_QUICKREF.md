# 🚀 Warm Deployment Quick Reference

**Last Updated:** December 2024  
**Status:** ✅ Ready to Use

---

## ⚡ TLDR - Deploy in 60 Seconds

1. **Go to:** GitHub → Actions → "Deploy in Warm Mode"
2. **Click:** "Run workflow"
3. **Fill in:**
   - `action`: Select **warm**
   - `environment`: Select **dev** (or staging/prod)
   - `reason`: Type reason (optional, e.g., "Demo prep")
4. **Click:** "Run workflow"
5. ✅ **Wait 10-15 minutes** → Done!

---

## 📋 Usage Scenarios

### Scenario 1: Prepare for Demo
```
action: warm
environment: dev
reason: Demo tomorrow at 2pm
```
Apps will respond instantly—no cold starts! ✅

### Scenario 2: Save Money After Demo
```
action: cold
environment: dev
reason: Demo complete, back to cost-optimized
```
Apps scale to 0 when idle—saves $150-200/month ✅

### Scenario 3: Keep Staging Warm for QA
```
action: warm
environment: staging
reason: QA testing round 3
```
Staging always responsive ✅

---

## 🔧 Prerequisites Checklist

Verify these exist in: **Settings → Secrets and variables → Variables**

- ✅ `AZURE_CLIENT_ID`
- ✅ `AZURE_TENANT_ID`
- ✅ `AZURE_SUBSCRIPTION_ID`
- ✅ `AZURE_RESOURCE_GROUP_DEV`

**Missing any?** Add them before running workflow.

---

## 📊 Deployment Modes Comparison

| Aspect | Cold Mode (Default) | Warm Mode |
|--------|-------------------|-----------|
| **Min Replicas** | 0 | 1 |
| **Health Checks** | ❌ Disabled | ✅ Enabled |
| **Cost/Month** | ~$25-30 | ~$180-225 |
| **Response Time** | 5-15 seconds (cold start) | <100ms (instant) |
| **Best For** | Development, cost savings | Demos, testing, staging |

---

## 🎯 What Gets Deployed

The workflow updates all 5 Container Apps:

1. ✅ mortgage-api
2. ✅ products-api
3. ✅ eligibility-api
4. ✅ staff-web
5. ✅ mortgages-web

Each automatically configured based on selected mode.

---

## ⏱️ Workflow Timeline

| Step | Duration | Action |
|------|----------|--------|
| Azure Authentication | ~10s | Logs in to Azure |
| Resource Group Validation | ~5s | Verifies environment |
| Deployment | 1-2 min | Updates infrastructure |
| Waiting for Completion | 5-10 min | Monitors deployment |
| Verification | ~30s | Checks scaling config |
| **Total** | **10-15 min** | ⏳ Wait time |

---

## ✅ How to Verify It Worked

### In GitHub Actions
- ✅ Green checkmarks on all steps
- ✅ No red X marks
- ✅ Logs show "Deployment successful"

### In Azure Portal
1. Go to: **Container Apps → {app-name}**
2. Check: **Scale tab → Minimum replicas**
   - Warm mode: Should show **1**
   - Cold mode: Should show **0**

### Real-World Test
```bash
curl https://your-app-url/health
```
- Warm mode: Response in <100ms ✅
- Cold mode: Response in 5-15 seconds (first request only)

---

## ❓ Common Questions

**Q: Can I use this for production?**  
A: Yes! Warm mode works for any environment (dev/staging/prod). Just select the environment when running the workflow.

**Q: What if deployment fails?**  
A: Check the GitHub Actions logs (shows exact error). Most common issues: missing environment variables or invalid resource group name.

**Q: How do I cancel a running deployment?**  
A: Go to Actions → Running job → "Cancel workflow"

**Q: Can I switch back to cold mode?**  
A: Yes! Just run the workflow again with `action: cold`. No data loss.

**Q: Does this work with existing deployments?**  
A: Yes! It's non-destructive. Switching modes preserves all data and configurations.

**Q: Can I schedule warm/cold deployments?**  
A: Not yet. Currently manual via GitHub Actions. Future enhancement: auto-warm during business hours.

**Q: Is there a command-line alternative?**  
A: Yes! See [deployment-modes-quick-start.md](docs/deployment-modes-quick-start.md) for CLI commands using `example.bicepparam`.

---

## 📚 Full Documentation

| Document | Purpose | Read Time |
|----------|---------|-----------|
| [github-actions-warm-deployment-quick-setup.md](docs/github-actions-warm-deployment-quick-setup.md) | Quick setup guide | 5 min |
| [github-actions-warm-deployment.md](docs/github-actions-warm-deployment.md) | Full workflow details | 20 min |
| [deployment-modes-quick-start.md](docs/deployment-modes-quick-start.md) | CLI + GitHub Action comparison | 10 min |
| [deployment-modes.md](docs/deployment-modes.md) | Comprehensive deployment guide | 30 min |

---

## 🔗 Quick Links

- **GitHub Action:** [.github/workflows/deploy-warm.yml](.github/workflows/deploy-warm.yml)
- **Bicep Params:** [infra/warm-deployment.bicepparam](infra/warm-deployment.bicepparam)
- **Main Bicep:** [infra/main.bicep](infra/main.bicep)
- **GitHub Actions Tab:** https://github.com/eyeballpaul/Mortgage-Processing-Application/actions

---

## 🎓 Key Concepts

**Deployment Mode:** How your apps scale and perform
- **Cold:** Scales to 0 replicas when idle (saves money)
- **Warm:** Keeps minimum 1 replica running (always responsive)

**Health Checks:** Automatic monitoring of app health
- **Readiness Probe:** "Is app ready to serve requests?" (10s interval)
- **Liveness Probe:** "Is app still alive?" (30s interval)
- Enabled only in warm mode to avoid unnecessary startup load

**Container Apps:** Azure's serverless container hosting
- Automatically scales based on demand
- Configured via Bicep infrastructure-as-code
- No VMs or Kubernetes to manage

---

## 🚨 Troubleshooting

### "Workflow failed at step X"
1. Click the failed step in GitHub Actions
2. Read the error message
3. Check [github-actions-warm-deployment.md#troubleshooting](docs/github-actions-warm-deployment.md#troubleshooting)

### "Resource group not found"
Verify `AZURE_RESOURCE_GROUP_DEV` exists and is correctly named in GitHub variables.

### "Authentication failed"
Verify these GitHub variables exist:
- `AZURE_CLIENT_ID`
- `AZURE_TENANT_ID`
- `AZURE_SUBSCRIPTION_ID`

### "Deployment stuck at waiting"
Rerun the workflow. If still stuck after 30 minutes, cancel and check Azure Portal for errors.

---

## 💡 Pro Tips

1. **Before demo:** Run warm deployment 30 minutes early to let apps stabilize
2. **Cost control:** Use warm for active testing, cold for idle development
3. **Audit trail:** Always enter a reason for mode changes (helps track decisions)
4. **Switching:** You can switch modes multiple times—it's completely safe
5. **Multi-environment:** Use same workflow for dev, staging, and production

---

## 🎉 You're Ready!

Your deployment infrastructure now supports:
- ✅ Warm deployments (keep apps running)
- ✅ Cold deployments (save money)
- ✅ One-click GitHub Action
- ✅ CLI-based deployment
- ✅ Multi-environment support

**Next Step:** Go to Actions → "Deploy in Warm Mode" → Run workflow!

---

**Questions?** Check the full documentation files or review [github-actions-warm-deployment.md](docs/github-actions-warm-deployment.md).
