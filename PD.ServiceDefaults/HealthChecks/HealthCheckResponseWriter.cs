using Microsoft.AspNetCore.Diagnostics.HealthChecks;
using Microsoft.Extensions.Diagnostics.HealthChecks;
using System.Text.Json;

namespace PD.ServiceDefaults.HealthChecks;

public sealed class HealthCheckResponseWriter
{
    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        WriteIndented = false
    };

    public static async Task WriteResponseAsync(HttpContext context, HealthReport report)
    {
        context.Response.ContentType = "application/json";
        context.Response.StatusCode = report.Status == HealthStatus.Healthy ? StatusCodes.Status200OK : StatusCodes.Status503ServiceUnavailable;

        var checks = new Dictionary<string, ComponentHealth>();
        foreach (var (name, entry) in report.Entries)
        {
            checks[name] = new ComponentHealth
            {
                Status = entry.Status.ToString(),
                ResponseTimeMs = (long?)entry.Duration.TotalMilliseconds,
                LastChecked = DateTime.UtcNow,
                Details = entry.Data?.Count > 0 ? new Dictionary<string, object>(entry.Data) : null,
                Error = entry.Exception?.Message
            };
        }

        var response = new HealthCheckResponse
        {
            Status = report.Status.ToString(),
            Timestamp = DateTime.UtcNow,
            Checks = checks,
            Version = GetAssemblyVersion(),
            Runtime = System.Runtime.InteropServices.RuntimeInformation.FrameworkDescription,
            Environment = context.RequestServices.GetService<IWebHostEnvironment>()?.EnvironmentName
        };

        var json = JsonSerializer.Serialize(response, JsonOptions);
        await context.Response.WriteAsync(json);
    }

    private static string? GetAssemblyVersion()
    {
        var assembly = typeof(HealthCheckResponseWriter).Assembly;
        return assembly.GetName().Version?.ToString();
    }

    private sealed record HealthCheckResponse
    {
        public string Status { get; init; } = "Healthy";
        public DateTime Timestamp { get; init; } = DateTime.UtcNow;
        public Dictionary<string, ComponentHealth> Checks { get; init; } = new();
        public string? Version { get; init; }
        public DateTime? BuildTime { get; init; }
        public string? Runtime { get; init; }
        public string? Environment { get; init; }
        public TimeSpan? Uptime { get; init; }
    }

    private sealed record ComponentHealth
    {
        public string Status { get; init; } = "Healthy";
        public long? ResponseTimeMs { get; init; }
        public DateTime LastChecked { get; init; } = DateTime.UtcNow;
        public Dictionary<string, object>? Details { get; init; }
        public string? Error { get; init; }
    }
}
