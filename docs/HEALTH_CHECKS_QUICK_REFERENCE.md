# Health Checks Quick Reference

## API Health Endpoints

### All APIs (Mortgages, Products, Eligibility)

| Endpoint | Purpose | Status Codes |
|----------|---------|--------------|
| `GET /health/live` | Liveness probe - Container restarts if 503 | 200 OK / 503 Unavailable |
| `GET /health/ready` | Readiness probe - Removes from LB if 503 | 200 OK / 503 Unavailable |
| `GET /health` | Full health report | 200 OK / 503 Unavailable |

### Mortgages API Only

| Endpoint | Purpose |
|----------|---------|
| `GET /health/dependencies` | Check all dependent services |
| `GET /health/deep` | Detailed diagnostics (database, deps, system) |

## Example Responses

### Healthy Response (200 OK)
```json
{
  "status": "Healthy",
  "timestamp": "2024-12-04T17:30:00Z",
  "version": "1.0.0",
  "runtime": ".NET 11.0",
  "environment": "Production",
  "checks": {
    "mortgage-storage": {
      "status": "Healthy",
      "responseTime": 12,
      "lastChecked": "2024-12-04T17:30:00Z"
    }
  }
}
```

### Unhealthy Response (503 Service Unavailable)
```json
{
  "status": "Unhealthy",
  "timestamp": "2024-12-04T17:30:00Z",
  "checks": {
    "mortgage-storage": {
      "status": "Unhealthy",
      "responseTime": 5000,
      "error": "Failed to verify database connectivity"
    }
  }
}
```

## Testing Health Endpoints

### cURL Commands
```bash
# Check if app is alive
curl -i http://localhost:5000/health/live

# Check if app is ready for traffic
curl -i http://localhost:5000/health/ready

# Get full health report with details
curl -i http://localhost:5000/health

# Pretty print the response
curl -s http://localhost:5000/health | jq .

# Check specific component
curl -s http://localhost:5000/health | jq '.checks.database'
```

### PowerShell
```powershell
$response = Invoke-WebRequest -Uri "http://localhost:5000/health" -UseBasicParsing
$health = $response.Content | ConvertFrom-Json
$health.status
```

## What Gets Checked

### Mortgages API
- ✓ Database connectivity (SQL Server)
- ✓ Products API availability
- ✓ Eligibility API availability
- ✓ System resources (memory)

### Products API
- ✓ Product catalog availability
- ✓ System resources (memory)

### Eligibility API
- ✓ System resources (memory)

## Interpreting Status Codes

| Status | HTTP Code | Meaning | Action |
|--------|-----------|---------|--------|
| Healthy | 200 | ✓ All checks passed | None needed |
| Degraded | 200 | ⚠ Some checks failed | Monitor, may need investigation |
| Unhealthy | 503 | ❌ Critical failure | Immediate investigation required |

## Azure Container Apps Integration

Health probes run automatically:

**Readiness Probe** (`/health/ready`)
- Every 10 seconds
- Checks database and all dependencies
- 3 failures → remove from load balancer

**Liveness Probe** (`/health/live`)
- Every 30 seconds
- Checks if app is still running
- 3 failures → restart container

## Monitoring in Azure

### Application Insights Query
```kusto
customMetrics
| where name == "HealthCheck.Status"
| where customDimensions.status == "Unhealthy"
| summarize count() by bin(timestamp, 5m)
| render timechart
```

### Via Azure CLI
```bash
# Check container status
az containerapp show -g <resource-group> -n <app-name> --query "properties.template.containers[0].probes"

# View recent logs (shows health check failures)
az containerapp logs show -g <resource-group> -n <app-name> --follow
```

## Common Issues & Solutions

### "Service Unavailable (503)" on Ready Probe
**Cause:** Database connection failed  
**Fix:**
1. Check DB connection string in appsettings.json
2. Verify database server is running
3. Check firewall rules allow connection
4. Wait for database to finish startup

### "Service Unavailable (503)" on Products Check
**Cause:** Products API unreachable  
**Fix:**
1. Verify Products API is deployed and running
2. Check network connectivity between services
3. Verify service discovery is working
4. Check Products API health: `curl http://products-api/health`

### High Response Times in Health Check
**Cause:** Database or network slowness  
**Fix:**
1. Check database performance
2. Verify network latency
3. Scale up container memory/CPU
4. Add indexes if queries are slow

## Development vs Production

### Development (Cold Mode)
- Health checks are **disabled**
- Saves cost during development
- First request incurs startup delay
- Scale down to 0 replicas when idle

### Production (Warm Mode)
- Health checks are **enabled**
- Maintains 1+ replicas running
- Instant response to requests
- Higher operational cost but better reliability

## See Also

- Full documentation: `/docs/HEALTH_CHECKS.md`
- Implementation details: `/HEALTH_CHECKS_IMPLEMENTATION.md`
- API documentation: `/docs/API_DOCUMENTATION.md`

---

**Last Updated**: 2024-12-04  
**Version**: 1.0
