# Health Checks & Monitoring Configuration

**Last Updated**: 2024-12-04  
**Document Version**: 1.0  
**Status**: Active  

---

## Table of Contents

1. [Overview](#overview)
2. [Health Check Endpoints](#health-check-endpoints)
3. [Probe Configuration](#probe-configuration)
4. [Interpreting Health Checks](#interpreting-health-checks)
5. [Troubleshooting](#troubleshooting)
6. [Monitoring Setup](#monitoring-setup)

---

## Overview

Health checks are automated tests that verify if services are running and ready to handle traffic.

### Types of Probes

**Liveness Probe** (`/health/live`)
- **Purpose**: Is the service running?
- **Action on failure**: Restart container
- **Response**: 200 if running, 503 if crashed
- **Checks**: Basic HTTP connectivity only

**Readiness Probe** (`/health/ready`)
- **Purpose**: Is the service ready for traffic?
- **Action on failure**: Remove from load balancer
- **Response**: 200 if ready, 503 if not ready
- **Checks**: Database, dependencies, resources

**Deep Health** (`/health`)
- **Purpose**: Detailed health status
- **Action on failure**: For manual investigation
- **Response**: Detailed status object
- **Checks**: All available diagnostics

---

## Health Check Endpoints

### 1. Liveness Probe

**Endpoint**: `GET /health/live`

**Purpose**: Container orchestrator uses this to know if pod/container should be restarted.

**Response Format**:
```json
{
  "status": "Healthy",
  "timestamp": "2024-12-04T17:30:00Z"
}
```

**HTTP Status**:
- **200 OK**: Service is running
- **503 Service Unavailable**: Service crashed or not responding

**Example Usage**:
```bash
curl -v http://localhost:5000/health/live

# Output:
# HTTP/1.1 200 OK
# {
#   "status": "Healthy",
#   "timestamp": "2024-12-04T17:30:00Z"
# }
```

**Configuration in Azure Container Apps**:
```bicep
livenessProbe: {
  httpGet: {
    path: '/health/live'
    port: 5000
  }
  initialDelaySeconds: 10
  periodSeconds: 30
  timeoutSeconds: 5
  failureThreshold: 3
}
```

### 2. Readiness Probe

**Endpoint**: `GET /health/ready`

**Purpose**: Container orchestrator uses this to know if traffic should be sent to pod.

**Response Format**:
```json
{
  "status": "Healthy|Degraded|Unhealthy",
  "timestamp": "2024-12-04T17:30:00Z",
  "checks": {
    "database": "Healthy",
    "products-api": "Healthy",
    "eligibility-api": "Healthy"
  }
}
```

**HTTP Status**:
- **200 OK**: Ready for traffic
- **503 Service Unavailable**: Not ready (database down, dependency failed)

**Example Usage**:
```bash
curl -v http://localhost:5000/health/ready

# Output:
# HTTP/1.1 200 OK
# {
#   "status": "Healthy",
#   "checks": {
#     "database": "Healthy",
#     "products-api": "Healthy"
#   }
# }
```

**Configuration in Azure Container Apps**:
```bicep
readinessProbe: {
  httpGet: {
    path: '/health/ready'
    port: 5000
  }
  initialDelaySeconds: 30
  periodSeconds: 10
  timeoutSeconds: 5
  successThreshold: 1
  failureThreshold: 3
}
```

### 3. Deep Health Check

**Endpoint**: `GET /health` or `/health/deep`

**Purpose**: Detailed diagnostics for manual investigation.

**Response Format**:
```json
{
  "status": "Healthy",
  "timestamp": "2024-12-04T17:30:00Z",
  "version": "1.0.0",
  "buildTime": "2024-12-04T16:00:00Z",
  "runtime": ".NET 9.0",
  "environment": "Production",
  "uptime": "72:15:30",
  "checks": {
    "database": {
      "status": "Healthy",
      "responseTime": "12ms",
      "lastChecked": "2024-12-04T17:30:00Z"
    },
    "products-api": {
      "status": "Healthy",
      "responseTime": "45ms",
      "lastChecked": "2024-12-04T17:30:00Z"
    },
    "eligibility-api": {
      "status": "Healthy",
      "responseTime": "38ms",
      "lastChecked": "2024-12-04T17:30:00Z"
    },
    "memory": {
      "status": "Healthy",
      "usedMB": 512,
      "maxMB": 2048,
      "percentUsed": 25
    },
    "disk": {
      "status": "Healthy",
      "usedGB": 2,
      "maxGB": 10,
      "percentUsed": 20
    }
  }
}
```

**Example Usage**:
```bash
curl -s http://localhost:5000/health | jq .

# Or query specific check
curl -s http://localhost:5000/health | jq '.checks.database'
```

---

## Probe Configuration

### Azure Container Apps Configuration

```bicep
param containerAppName string = 'mortgages-api'
param environment string = 'prod'

resource containerApp 'Microsoft.App/containerApps@2023-05-02' = {
  name: containerAppName
  location: resourceGroup().location
  
  properties: {
    template: {
      containers: [
        {
          name: 'api'
          image: 'mortgages-api:latest'
          probes: [
            {
              type: 'Liveness'
              httpGet: {
                path: '/health/live'
                port: 5000
              }
              initialDelaySeconds: 10
              periodSeconds: 30
              timeoutSeconds: 5
              failureThreshold: 3
            }
            {
              type: 'Readiness'
              httpGet: {
                path: '/health/ready'
                port: 5000
              }
              initialDelaySeconds: 30
              periodSeconds: 10
              timeoutSeconds: 5
              successThreshold: 1
              failureThreshold: 3
            }
          ]
        }
      ]
    }
  }
}
```

### Configuration Parameters

| Parameter | Recommended | Notes |
|-----------|-------------|-------|
| `initialDelaySeconds` | 10-30 | Wait before first probe |
| `periodSeconds` | 10-30 | Check interval (smaller = faster detection) |
| `timeoutSeconds` | 5 | Max time to wait for response |
| `successThreshold` | 1 | Consecutive successes to mark healthy |
| `failureThreshold` | 3 | Consecutive failures before action |

### Response Time Targets

| Probe | Target | Notes |
|-------|--------|-------|
| Liveness | <200ms | Should be very fast |
| Readiness | <500ms | May check dependencies |
| Deep | <2s | Runs all diagnostics |

---

## Interpreting Health Checks

### Status Meanings

**Healthy** ✅
- All checks passed
- Ready for traffic
- Expected status during normal operation

**Degraded** ⚠️
- Some checks failed, but service can still operate
- May indicate performance issue or partial dependency failure
- Investigate but service may continue

**Unhealthy** ❌
- Critical checks failed
- Service cannot operate normally
- Should trigger alerts and intervention

### Examples

**All Healthy**:
```json
{
  "status": "Healthy",
  "checks": {
    "database": "Healthy",
    "products-api": "Healthy",
    "memory": "Healthy"
  }
}
```
→ ✅ **Action**: None, everything normal

**Degraded - Slow Dependency**:
```json
{
  "status": "Degraded",
  "checks": {
    "database": "Healthy",
    "products-api": "Degraded",  // Slower than expected
    "memory": "Healthy"
  }
}
```
→ ⚠️ **Action**: Investigate Products API, monitor performance

**Unhealthy - Database Down**:
```json
{
  "status": "Unhealthy",
  "checks": {
    "database": "Unhealthy",  // Cannot connect
    "products-api": "Healthy",
    "memory": "Healthy"
  }
}
```
→ ❌ **Action**: Check database server, restart service, page on-call

---

## Monitoring Health Checks

### Automated Monitoring

```bash
# Check health every minute
watch -n 60 "curl -s http://localhost:5000/health | jq '.status'"

# Check specific component
watch -n 10 "curl -s http://localhost:5000/health | jq '.checks.database'"

# Alert on unhealthy status
while true; do
  STATUS=$(curl -s http://localhost:5000/health | jq -r '.status')
  if [[ "$STATUS" != "Healthy" ]]; then
    echo "⚠️ Alert: Service status is $STATUS"
    # Send alert (Slack, PagerDuty, etc.)
  fi
  sleep 30
done
```

### Application Insights Queries

```kusto
// Count health check status over time
customMetrics
| where name == "HealthCheck.Status"
| summarize count() by tostring(customDimensions.status), bin(timestamp, 1m)
| render timechart

// Find services with failures
customMetrics
| where name == "HealthCheck.ComponentStatus"
| where customDimensions.status == "Unhealthy"
| summarize count() by customDimensions.component
| order by count_ desc

// Check response times
customMetrics
| where name == "HealthCheck.ResponseTime"
| summarize avg(value), max(value), percentile(value, 95) by customDimensions.component
```

### Alerting Rules

**Alert 1: Liveness Probe Failing**
```
Condition: Liveness probe returns 503 for 2+ consecutive checks
Threshold: 60 seconds
Action: Page on-call engineer, trigger auto-restart
```

**Alert 2: Readiness Probe Failing**
```
Condition: Readiness probe returns 503 for 3+ consecutive checks
Threshold: 90 seconds
Action: Remove from load balancer, page on-call engineer
```

**Alert 3: Database Check Failing**
```
Condition: Health check shows database as Unhealthy
Threshold: 30 seconds
Action: Page database administrator, begin incident response
```

---

## Troubleshooting

### Liveness Probe Failing

**Symptom**: Container keeps restarting

**Diagnosis**:
```bash
# Check application logs
az containerapp logs show -g <rg> -n <service> --follow

# Check if service responds at all
curl -v http://localhost:5000/health/live
```

**Common Causes & Solutions**:

1. **Service crashed**
   - Check logs for exceptions
   - Restart container with: `az containerapp revision restart ...`
   - Review recent deployments

2. **Port mismatch**
   - Verify app listens on port 5000
   - Check bicep configuration matches app port
   - Restart with correct port

3. **Memory exhausted**
   - Check memory usage: `free -h`
   - Increase memory limit in bicep
   - Look for memory leaks in logs

### Readiness Probe Failing

**Symptom**: Service receives 503, removed from load balancer

**Diagnosis**:
```bash
# Check deep health
curl -s http://localhost:5000/health | jq '.checks'

# Check specific failing component
curl -s http://localhost:5000/health | jq '.checks.database'
```

**Common Causes & Solutions**:

1. **Database unavailable**
   - Verify connection string is correct
   - Check database server is running
   - Verify firewall rules allow connection
   - Wait for database startup

2. **Dependency timeout**
   - Products API down? Check its health
   - Increase timeout in health check config
   - Increase readiness probe timeout

3. **Insufficient resources**
   - Service running but slow
   - Increase CPU/memory allocation
   - Check for resource limits being hit

### Health Check Returning 500 Error

**Symptom**: Health endpoint itself crashes

**Diagnosis**:
```bash
# Try hitting health endpoint directly
curl -v http://localhost:5000/health

# Check application startup logs
tail -100 /var/log/app.log
```

**Common Causes**:

1. **Health check not implemented**
   - Verify Program.cs includes health check middleware
   - Check appsettings has health check configuration

2. **Health check dependencies missing**
   - Verify database connection string configured
   - Verify dependency services are accessible
   - Check configuration is loaded correctly

3. **Timeout in health checks**
   - One dependency is hanging
   - Increase health check timeout
   - Investigate slow dependency

---

## Kubernetes (Alternative to Container Apps)

If using Kubernetes instead of Azure Container Apps:

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: mortgages-api
spec:
  template:
    spec:
      containers:
      - name: api
        image: mortgages-api:latest
        ports:
        - containerPort: 5000
        
        # Liveness probe
        livenessProbe:
          httpGet:
            path: /health/live
            port: 5000
          initialDelaySeconds: 10
          periodSeconds: 30
          timeoutSeconds: 5
          failureThreshold: 3
        
        # Readiness probe
        readinessProbe:
          httpGet:
            path: /health/ready
            port: 5000
          initialDelaySeconds: 30
          periodSeconds: 10
          timeoutSeconds: 5
          failureThreshold: 3
```

---

## See Also

- [CI/CD Pipelines](./CI_CD_PIPELINES.md) - Deployment procedures
- [Incident Response](./INCIDENT_RESPONSE.md) - What to do when health checks fail
- [Logging & Monitoring](./LOGGING_AND_MONITORING.md) - Log queries and analysis
