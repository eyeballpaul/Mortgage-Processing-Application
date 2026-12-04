# Logging Quick Start Guide

A quick reference for developers on how to use logging in the Mortgage Processing Application.

## Basic Logging

### Injecting ILogger

```csharp
public class MortgageService
{
    private readonly ILogger<MortgageService> _logger;

    public MortgageService(ILogger<MortgageService> logger)
    {
        _logger = logger;
    }

    public async Task ProcessApplication(int applicationId)
    {
        _logger.LogInformation("Processing application {ApplicationId}", applicationId);
    }
}
```

### Log Levels

```csharp
// Use for critical errors that require immediate attention
_logger.LogError("Failed to save mortgage: {Reason}", ex.Message);

// Use for warnings about unexpected situations
_logger.LogWarning("Unusual request pattern from IP {IpAddress}", ipAddress);

// Use for important business events
_logger.LogInformation("Application submitted: {Id}", applicationId);

// Use for detailed diagnostic info (dev only)
_logger.LogDebug("Loaded configuration from {Path}", configPath);
```

## Common Logging Patterns

### Logging with Exceptions

```csharp
try
{
    await _mortgageRepository.SaveAsync(mortgage);
}
catch (Exception ex)
{
    _logger.LogError(ex, "Failed to save mortgage {MortgageId}: {Error}", 
        mortgageId, ex.Message);
    throw;
}
```

### Logging Method Entry/Exit

```csharp
public async Task<Mortgage> GetMortgageAsync(int id)
{
    _logger.LogDebug("Getting mortgage {MortgageId}", id);
    
    try
    {
        var mortgage = await _repository.GetAsync(id);
        _logger.LogDebug("Successfully retrieved mortgage {MortgageId}", id);
        return mortgage;
    }
    catch (Exception ex)
    {
        _logger.LogError(ex, "Error retrieving mortgage {MortgageId}", id);
        throw;
    }
}
```

### Logging Business Events

```csharp
public async Task ApproveApplicationAsync(int applicationId)
{
    var application = await _repository.GetAsync(applicationId);
    application.Status = ApplicationStatus.Approved;
    
    await _repository.SaveAsync(application);
    
    _logger.LogInformation(
        "Application approved: {ApplicationId} Amount: {Amount} Applicant: {Applicant}",
        applicationId, 
        application.Amount, 
        application.ApplicantName);
}
```

### Logging with Context

```csharp
using (LogContext.PushProperty("UserId", userId))
using (LogContext.PushProperty("RequestType", "MortgageApplication"))
{
    // All logs within this block include UserId and RequestType
    _logger.LogInformation("Processing request");
    await ProcessApplicationAsync(applicationId);
}
```

## Correlation IDs

Correlation IDs are automatically managed by the middleware. They appear in:
- Response headers as `X-Correlation-ID`
- All logs as a property
- All inter-service calls

### Accessing Correlation ID Programmatically

```csharp
// The correlation ID is automatically in LogContext
// and included in all logs without additional code
_logger.LogInformation("User action: {Action}", action);
// This log will include CorrelationId automatically
```

### Using Correlation ID for Inter-Service Calls

```csharp
var correlationId = Request.HttpContext.TraceIdentifier; // or from header
var request = new HttpRequestMessage(HttpMethod.Get, "/api/data");
request.Headers.Add("X-Correlation-ID", correlationId);
var response = await _httpClient.SendAsync(request);
```

## Best Practices

### ✅ DO

```csharp
// Log with structured properties
_logger.LogInformation("Mortgage created: {MortgageId} Amount: {Amount}", 
    mortgageId, amount);

// Use meaningful property names
_logger.LogWarning("Unusual activity from {UserId} at {Time}", userId, DateTime.UtcNow);

// Include IDs for traceability
_logger.LogError("Failed to process {ApplicationId}", applicationId);
```

### ❌ DON'T

```csharp
// Don't use string interpolation (loses structured properties)
_logger.LogInformation($"Mortgage created: {mortgageId}");

// Never log sensitive data
_logger.LogInformation("User password: {Password}", password); // NEVER!

// Don't log large objects
_logger.LogInformation("User data: {User}", largeUserObject);

// Don't use MessageFormat without named parameters
_logger.LogInformation("Processing {0}", applicationId); // Loses structure
```

## Troubleshooting

### Logs not appearing in console

1. Check log level in `appsettings.json`
2. Verify Serilog is configured in Program.cs
3. Run with `--verbose` flag for more details

### Logs not in Application Insights

1. Verify Connection String is correct
2. Check network connectivity to Application Insights
3. Check Azure quota hasn't been exceeded

### High log volume

Consider:
- Raising minimum log level to Information
- Disabling Debug logging in production
- Using sampling for high-volume operations

## Example: Complete Flow

```csharp
public class MortgageApplicationService
{
    private readonly ILogger<MortgageApplicationService> _logger;
    private readonly IMortgageRepository _repository;

    public MortgageApplicationService(
        ILogger<MortgageApplicationService> logger,
        IMortgageRepository repository)
    {
        _logger = logger;
        _repository = repository;
    }

    public async Task<Result> ProcessApplicationAsync(MortgageApplicationDto dto)
    {
        using (LogContext.PushProperty("ApplicationType", dto.Type))
        {
            _logger.LogInformation("Processing new application from {Applicant}", 
                dto.ApplicantName);

            try
            {
                var application = new MortgageApplication
                {
                    ApplicantName = dto.ApplicantName,
                    Amount = dto.Amount,
                    // ... other properties
                };

                _logger.LogDebug("Validating application data");
                var validationResult = Validate(application);
                
                if (!validationResult.IsValid)
                {
                    _logger.LogWarning("Validation failed: {Errors}", 
                        validationResult.Errors);
                    return Result.Failure(validationResult.Errors);
                }

                _logger.LogDebug("Saving application to database");
                var saved = await _repository.SaveAsync(application);

                _logger.LogInformation(
                    "Application processed successfully: {ApplicationId} " +
                    "Amount: {Amount} Status: {Status}",
                    saved.Id, saved.Amount, saved.Status);

                return Result.Success(saved);
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, 
                    "Failed to process application from {Applicant}: {Error}",
                    dto.ApplicantName, ex.Message);
                throw;
            }
        }
    }
}
```

## Related Documentation

- Full guide: [LOGGING_AND_MONITORING.md](./LOGGING_AND_MONITORING.md)
- Application Insights: https://docs.microsoft.com/azure/azure-monitor/app/app-insights-overview
- Serilog: https://serilog.net/
- Structured Logging: https://serilog.net/structured-logging/
