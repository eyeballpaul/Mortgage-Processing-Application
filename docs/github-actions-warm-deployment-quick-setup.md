# Quick Setup: Warm Deployment GitHub Action

## 🚀 TL;DR

You can now deploy in warm mode from GitHub Actions in 1 click!

## ✅ What You Need

The workflow uses your existing repository variables:
- ✓ `AZURE_CLIENT_ID`
- ✓ `AZURE_TENANT_ID`
- ✓ `AZURE_SUBSCRIPTION_ID`
- ✓ `AZURE_RESOURCE_GROUP_DEV` (or update the workflow for your group name)

**If you have only 1 resource group:** You may need to add one of the missing environment variables.

## 🎯 How to Use (One Click!)

### 1. Go to GitHub Actions
Navigate to: **Actions** → **Deploy in Warm Mode**

### 2. Click "Run workflow"

### 3. Select Options
- **action**: Choose `warm` or `cold`
- **environment**: Choose `dev` (or `staging`/`prod` if available)
- **reason** (optional): E.g., "Preparing demo" or "Testing session"

### 4. Click "Run workflow"

That's it! Deployment starts automatically.

---

## 📋 Complete Workflow (Step by Step)

```
1. Click "Actions" → "Deploy in Warm Mode"
                        ↓
2. Click "Run workflow" button (top right)
                        ↓
3. Fill in:
   - action: warm
   - environment: dev
   - reason: "My demo"
                        ↓
4. Click "Run workflow"
                        ↓
5. Wait 5-10 minutes (watch the logs)
                        ↓
6. ✓ Done! Apps now have instant responses
```

---

## 🔧 Setup (If Needed)

### Check/Add Environment Variables

1. Go to **Settings** → **Secrets and variables** → **Variables**
2. You need these variables (add any missing ones):

| Variable | Example Value |
|----------|---|
| `AZURE_CLIENT_ID` | `12345678-1234-1234-1234-123456789012` |
| `AZURE_TENANT_ID` | `87654321-4321-4321-4321-210987654321` |
| `AZURE_SUBSCRIPTION_ID` | `11111111-2222-3333-4444-555555555555` |
| `AZURE_RESOURCE_GROUP_DEV` | `mortgage-demo-rg` |

### For Multiple Environments

Add these if you use staging/prod:

| Variable | Example Value |
|----------|---|
| `AZURE_RESOURCE_GROUP_STAGING` | `mortgage-staging-rg` |
| `AZURE_RESOURCE_GROUP_PROD` | `mortgage-prod-rg` |

---

## 📊 Deployment Cost Impact

### Cold Mode (Current)
```
Monthly Cost: ~$25-30
Response Time: 5-15 seconds (cold start)
Best For: Development, testing
```

### Warm Mode (New)
```
Monthly Cost: ~$180-225
Response Time: <100ms (instant)
Best For: Demos, internal testing
```

---

## 🎬 Examples

### Example 1: Deploy Warm for a Demo Tomorrow

1. Go to **Actions** → **Deploy in Warm Mode**
2. Run workflow:
   - action: `warm`
   - environment: `dev`
   - reason: `Demo prep - stakeholder meeting tomorrow`
3. ✓ Your dev environment is now warm and responsive!

### Example 2: Save Money After Demo

1. Go to **Actions** → **Deploy in Warm Mode**
2. Run workflow:
   - action: `cold`
   - environment: `dev`
   - reason: `Demo complete, back to cost-optimized`
3. ✓ Now saving $150-200/month again!

### Example 3: Warm Staging for QA Testing

1. Go to **Actions** → **Deploy in Warm Mode**
2. Run workflow:
   - action: `warm`
   - environment: `staging`
   - reason: `QA round - need responsive environment`
3. ✓ Staging is warm for fast feedback loop!

---

## ✨ What Happens During Deployment

```
Authenticating to Azure ..................... ✓
Validating resource group ................... ✓
Deploying infrastructure .................... ✓ (1-2 min)
Waiting for deployment to complete ......... ✓ (3-8 min)
Verifying scaling configuration ............ ✓
  → mortgage-api:        Min=1, Max=3 ✓
  → products-api:        Min=1, Max=3 ✓
  → eligibility-api:     Min=1, Max=3 ✓
  → staff-web:           Min=1, Max=2 ✓
  → mortgages-web:       Min=1, Max=2 ✓
Uploading summary artifact ................. ✓

✓ DEPLOYMENT SUCCESS
Apps are now in WARM mode!
```

---

## 🔍 Monitor Deployment

### In GitHub Actions
- Watch the workflow logs in real-time
- Look for ✓ checkmarks for each step
- Timing: Usually 10-15 minutes total

### In Azure Portal
After deployment, check your apps:
1. Go to your **Container Apps environment**
2. Click each app (mortgage-api, products-api, etc.)
3. Look at **Scaling** → check **minReplicas**
   - Warm mode: minReplicas = 1 ✓
   - Cold mode: minReplicas = 0 ✓

### Manual Check via CLI
```bash
# After deployment, verify scaling
az containerapp show \
  --name mortgage-api \
  --resource-group <your-resource-group> \
  --query 'properties.template.scale'

# Output should be:
# In warm: { "minReplicas": 1, "maxReplicas": 3 }
# In cold: { "minReplicas": 0, "maxReplicas": 2 }
```

---

## ❓ Troubleshooting

### "Deployment failed" or "Resource group does not exist"
**Check:**
1. Variable `AZURE_RESOURCE_GROUP_DEV` is set correctly
2. Resource group name matches your actual Azure resource group
3. Service principal has permissions

**Fix:** Update the variable in **Settings** → **Secrets and variables** → **Variables**

### Deployment timeout (over 30 minutes)
**Check:**
1. Azure Portal for failed resources
2. Container App logs for health check failures

**Fix:** Retry the workflow. Usually succeeds on second attempt.

### Apps still have 0 replicas after "warm" deployment
**Check:**
1. Workflow showed "✓ SUCCESS"?
2. Have you waited 5+ minutes after deployment?
3. Azure Portal shows the right minReplicas setting?

**Fix:** Manually check with CLI and retry workflow if needed.

---

## 🎓 Learning Path

1. **First time?** Deploy warm using the GitHub Action (this!)
2. **Want details?** Read [Deployment Modes Quick Start](deployment-modes-quick-start.md)
3. **Need deep dive?** Read [Deployment Modes Guide](deployment-modes.md)
4. **Command line?** See [Quick Start Guide](deployment-modes-quick-start.md#deployment-commands)

---

## 💡 Tips

**💰 Cost Optimization:**
- Use warm for demos/testing only
- Switch back to cold after (saves $150-200/month)
- Schedule auto-switching (see advanced docs)

**⚡ Performance:**
- Warm mode = instant responses
- Perfect for stakeholder demos
- Good for QA feedback loops

**📋 Audit Trail:**
- Always add a reason when deploying
- Helps track why environment was switched
- Shows up in GitHub Actions logs

**🔄 Non-Destructive:**
- Switching modes doesn't delete anything
- No data loss
- Takes 10-15 minutes to apply changes

---

## 🚀 Next Steps

1. **Try it now:** Go to Actions → Deploy in Warm Mode → Run workflow
2. **Monitor:** Watch the logs in GitHub Actions
3. **Verify:** Check replica counts in Azure Portal
4. **Demo:** Your apps now have instant responses!

---

## 📚 More Information

- **Full workflow docs:** [GitHub Actions Warm Deployment](github-actions-warm-deployment.md)
- **Deployment modes overview:** [Deployment Modes Quick Start](deployment-modes-quick-start.md)
- **Technical details:** [Deployment Modes Guide](deployment-modes.md)

---

## 💬 Questions?

**Q: Can I deploy to staging or production?**
A: Yes! The workflow supports dev, staging, and prod (if variables are configured).

**Q: How long does it take?**
A: Usually 10-15 minutes from start to finish.

**Q: What if I make a mistake?**
A: No problem! Just run the workflow again with the correct settings.

**Q: Can I see the logs?**
A: Yes! Click the workflow run in GitHub Actions to see detailed logs.

**Q: Does this cost extra?**
A: No, the GitHub Action itself is free. You pay for Azure resources (see cost comparison above).

**Q: How do I know if it worked?**
A: 
1. GitHub Actions shows ✓ Success
2. Download the summary artifact
3. Check Azure Portal for replica counts
4. Try accessing your apps - should be instant!

---

Enjoy instant-response deployments! 🎉
