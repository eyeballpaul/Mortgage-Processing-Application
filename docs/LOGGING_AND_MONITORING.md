# Logging and Monitoring Guide

This document describes the logging and monitoring infrastructure for the Mortgage Processing Application.

## Overview

The application uses **Serilog** for structured logging with two primary sinks:
- **Console**: For local development and debugging
- **Application Insights**: For production monitoring and analytics

All logs are enriched with contextual information including correlation IDs, thread IDs, service names, and environments to enable better traceability and debugging.

## Log Levels

Serilog uses the following log levels, from most to least severe:

| Level | Usage |
|-------|-------|
| **Fatal** | Critical errors that may cause application shutdown |
| **Error** | Error conditions that require immediate attention |
| **Warning** | Potential issues or unexpected situations |
| **Information** | Important business events and state changes |
| **Debug** | Detailed diagnostic information |
| **Verbose** | Very detailed diagnostic information (not used by default) |

### Configuration

- **Local (Development)**: Log level is set to `Debug` to capture detailed diagnostic information
- **Production**: Log level is set to `Information` to reduce noise while capturing important events

Configure via `appsettings.json`:
```json
{
  "Serilog": {
    "MinimumLevel": "Information"
  }
}
```

## Structured Logging

All logs are structured using Serilog's property-based approach. This allows for easy parsing and querying in Application Insights.

### Log Properties

Every log entry includes:
- **Timestamp**: UTC timestamp of the log event
- **Level**: Severity level (Information, Warning, Error, etc.)
- **MessageTemplate**: The log message with named placeholders
- **Properties**: Named values extracted from the log context

### Example

```csharp
// Log with structured properties
logger.LogInformation(
    "Mortgage application submitted: {ApplicationId} from {ApplicantEmail}",
    applicationId,
    applicantEmail
);

// In Application Insights, this creates searchable properties:
// - ApplicationId
// - ApplicantEmail
```

## Correlation IDs

Correlation IDs enable tracing of requests across multiple services and components.

### How They Work

1. Each HTTP request receives a unique `X-Correlation-ID` header
2. If a request includes an `X-Correlation-ID`, it is preserved for the entire request lifecycle
3. If not present, a new GUID is automatically generated
4. The correlation ID is stored in the Serilog `LogContext` and included in all subsequent logs
5. When calling other services, the correlation ID is propagated via the same header

### Using Correlation IDs

The correlation ID is automatically included in all logs. You can access it programmatically:

```csharp
// Set in LogContext
using (LogContext.PushProperty("CorrelationId", correlationId))
{
    // All logs within this scope include the CorrelationId property
    logger.LogInformation("Processing request");
}
```

### Querying Logs by Correlation ID

In Application Insights, search for logs by correlation ID:

```kusto
traces
| where customDimensions.CorrelationId == "12345-67890-abcde"
| order by timestamp desc
```

## Exception Logging

Exceptions are logged with full context through the Global Exception Handler Middleware.

### Exception Handler

The `GlobalExceptionHandlerMiddleware` catches all unhandled exceptions and:
1. Generates a unique error correlation ID
2. Logs the exception with full stack trace and context
3. Returns a standardized RFC 7807 Problem Details response

### Problem Details Format

Error responses follow the RFC 7807 standard:

```json
{
  "type": "https://api.example.com/errors/validation",
  "title": "Validation Error",
  "status": 400,
  "detail": "One or more validation errors occurred.",
  "instance": "/api/mortgages/123",
  "traceId": "0HN7G56T2KQ4N:00000001"
}
```

### Logging Exceptions

Always log exceptions with context:

```csharp
try
{
    // Operation
}
catch (InvalidOperationException ex)
{
    logger.LogError(ex,
        "Failed to process mortgage application {ApplicationId}",
        applicationId
    );
    throw;
}
```

## Application Insights Integration

### Connecting to Application Insights

The application sends logs to Application Insights using the connection string from configuration.

Configure in `appsettings.json`:

```json
{
  "ApplicationInsights": {
    "InstrumentationKey": "your-key-here"
  }
}
```

Or use connection string from Key Vault:

```json
{
  "ApplicationInsights": {
    "ConnectionString": "InstrumentationKey=...;IngestionEndpoint=..."
  }
}
```

### Accessing Application Insights

1. Navigate to your Application Insights resource in the Azure Portal
2. Use the **Logs** section to query logs using KQL (Kusto Query Language)
3. Use **Live Metrics** to monitor real-time application health
4. Create custom dashboards and alerts for important metrics

### Common Queries

#### Find all errors in the last hour
```kusto
traces
| where severity == "Error"
| where timestamp > ago(1h)
| order by timestamp desc
```

#### Find slow requests
```kusto
requests
| where duration > 5000
| order by duration desc
| limit 10
```

#### Trace a specific user's requests
```kusto
traces
| where customDimensions.UserId == "user-123"
| order by timestamp desc
```

#### Find exceptions with stack traces
```kusto
traces
| where severity == "Error"
| where message contains "Exception"
| project timestamp, message, details=tostring(customDimensions)
| limit 20
```

## Sensitive Data Protection

### PII Masking

The application automatically excludes sensitive data from logs:

- **Passwords**: Never logged
- **API Keys**: Never logged
- **Personal Information**: Redact or use IDs instead
- **Credit Card Numbers**: Never logged
- **SSN/Tax IDs**: Use masked format only

### Guidelines

✅ **DO:**
```csharp
logger.LogInformation("User {UserId} logged in", userId);
logger.LogInformation("Mortgage amount: {Amount}", mortgageAmount);
logger.LogWarning("Invalid login attempt from IP {RemoteIp}", remoteIp);
```

❌ **DON'T:**
```csharp
logger.LogInformation("User password: {Password}", password); // NEVER!
logger.LogInformation("SSN: {Ssn}", socialSecurityNumber); // NEVER!
logger.LogInformation("API Key: {ApiKey}", apiKey); // NEVER!
```

## Log Retention Policies

### Storage Duration

- **Development**: Logs are stored locally in the console and in-memory
- **Production (Application Insights)**:
  - **Hot storage**: 90 days (fully queryable)
  - **Archive**: 2 years (exportable)
  - **Retention**: Configurable per workspace

### Configuring Retention

In Azure Portal:
1. Navigate to your Application Insights resource
2. Go to Usage and estimated costs
3. Set the data retention period (1-2555 days)

## Performance Considerations

### Logging Impact

- Serilog is designed for high performance with minimal overhead
- Structured logging has negligible performance impact compared to string concatenation
- Buffering and batching reduce Application Insights ingestion overhead

### Best Practices

1. **Avoid logging in tight loops**: Cache log settings and contexts
2. **Use appropriate levels**: Info for important events, Debug for detailed diagnostics
3. **Batch operations**: Log summaries rather than individual items for bulk operations
4. **Filter sensitive operations**: Disable logging for high-frequency, low-value operations

### Monitoring Log Volume

Monitor your log ingestion rates in Application Insights:

```kusto
traces
| summarize count() by bin(timestamp, 1h)
| order by timestamp desc
```

## Adding Custom Log Context

### Using LogContext

Add custom properties to all logs within a scope:

```csharp
using (LogContext.PushProperty("RequestType", "MortgageApplication"))
using (LogContext.PushProperty("Priority", "High"))
{
    logger.LogInformation("Processing application");
    // Both RequestType and Priority are included in the log
}
```

### Application-Wide Context

For properties that should be included in all logs, add them during configuration:

```csharp
var loggerConfig = new LoggerConfiguration()
    .Enrich.WithProperty("ServiceName", "mortgage-api")
    .Enrich.WithProperty("Environment", env.EnvironmentName);
```

## Debugging with Logs

### Finding Related Logs

1. Get the correlation ID from the response header or error message
2. Search Application Insights for logs with that correlation ID
3. All logs for that request chain will be displayed in order

### Analyzing Request Flow

```kusto
traces
| where customDimensions.CorrelationId == "target-id"
| order by timestamp asc
| project timestamp, message, severity, operation_Name
```

### Performance Profiling

Identify slow operations:

```kusto
traces
| where customDimensions.OperationDuration > 1000
| summarize count() by operation_Name
| order by count_ desc
```

## Troubleshooting

### Logs Not Appearing in Console

1. Check log level configuration in `appsettings.json`
2. Verify Serilog is properly configured in Program.cs
3. Check that the console sink is added to the logger configuration

### Logs Not Appearing in Application Insights

1. Verify the Application Insights connection string is correct
2. Check firewall/network rules allow outbound connections
3. Verify the managed identity has permissions to Application Insights
4. Check Application Insights quota hasn't been exceeded

### High Log Volume

1. Review log level settings - consider raising to Information
2. Check for infinite loops or recursive logging
3. Analyze Application Insights queries to identify noisy components
4. Consider sampling for high-volume operations

## Related Documentation

- [Serilog Documentation](https://serilog.net)
- [Application Insights Documentation](https://docs.microsoft.com/en-us/azure/azure-monitor/app/app-insights-overview)
- [RFC 7807 Problem Details](https://tools.ietf.org/html/rfc7807)
- [Kusto Query Language](https://docs.microsoft.com/en-us/azure/data-explorer/kusto/query/)
