using System.Threading.RateLimiting;
using Microsoft.AspNetCore.RateLimiting;

namespace PD.ServiceDefaults.Configuration;

/// <summary>
/// Rate limiting configuration for the mortgage processing APIs.
/// </summary>
public sealed class RateLimitingSettings
{
    public const string SectionName = "RateLimiting";
    
    /// <summary>
    /// Whether rate limiting is enabled
    /// </summary>
    public bool Enabled { get; set; } = true;

    /// <summary>
    /// Global rate limit: requests per minute per IP
    /// </summary>
    public int GlobalRequestsPerMinute { get; set; } = 100;

    /// <summary>
    /// Rate limit for authenticated users (multiplier of global limit)
    /// </summary>
    public int AuthenticatedMultiplier { get; set; } = 10;

    /// <summary>
    /// Queue limit for requests waiting to be processed
    /// </summary>
    public int QueueLimit { get; set; } = 0;

    /// <summary>
    /// Custom per-endpoint rate limits (endpoint path => requests per minute)
    /// </summary>
    public Dictionary<string, int> EndpointLimits { get; set; } = new();
}

/// <summary>
/// Extension methods for rate limiting configuration.
/// </summary>
public static class RateLimitingConfigurationExtensions
{
    /// <summary>
    /// Adds comprehensive rate limiting to services.
    /// </summary>
    public static IServiceCollection AddMortgageApiRateLimiting(
        this IServiceCollection services,
        IConfiguration configuration)
    {
        var rateLimitingSettings = new RateLimitingSettings();
        configuration.GetSection(RateLimitingSettings.SectionName).Bind(rateLimitingSettings);

        services.AddRateLimiter(options =>
        {
            options.RejectionStatusCode = StatusCodes.Status429TooManyRequests;

            if (!rateLimitingSettings.Enabled)
            {
                // If rate limiting is disabled, use a no-op limiter for all requests
                options.GlobalLimiter = PartitionedRateLimiter.Create<HttpContext, string>(_ =>
                    RateLimitPartition.GetNoLimiter("disabled"));
                return;
            }

            // Global limiter: IP-based rate limiting
            options.GlobalLimiter = PartitionedRateLimiter.Create<HttpContext, string>(context =>
            {
                var remoteIp = context.Connection.RemoteIpAddress?.ToString() ?? "unknown";
                
                // Check if user is authenticated for higher limits
                bool isAuthenticated = context.User.Identity?.IsAuthenticated ?? false;
                int limit = rateLimitingSettings.GlobalRequestsPerMinute;
                
                if (isAuthenticated)
                {
                    limit *= rateLimitingSettings.AuthenticatedMultiplier;
                }

                // Check for endpoint-specific limits
                var requestPath = context.Request.Path.Value ?? "/";
                foreach (var (endpoint, endpointLimit) in rateLimitingSettings.EndpointLimits)
                {
                    if (requestPath.StartsWith(endpoint, StringComparison.OrdinalIgnoreCase))
                    {
                        limit = endpointLimit;
                        break;
                    }
                }

                // Health check endpoints should not be rate limited
                if (requestPath.StartsWith("/health/", StringComparison.OrdinalIgnoreCase) ||
                    requestPath == "/health")
                {
                    return RateLimitPartition.GetNoLimiter("health");
                }

                return RateLimitPartition.GetFixedWindowLimiter(remoteIp, _ => new FixedWindowRateLimiterOptions
                {
                    PermitLimit = limit,
                    Window = TimeSpan.FromMinutes(1),
                    QueueLimit = rateLimitingSettings.QueueLimit,
                    AutoReplenishment = true
                });
            });

            // Handle rate limit exceeded responses
            options.OnRejected = async (context, _) =>
            {
                context.HttpContext.Response.StatusCode = StatusCodes.Status429TooManyRequests;
                
                // Add Retry-After header (seconds)
                context.HttpContext.Response.Headers["Retry-After"] = "60";
                
                // Log the rate limit violation
                var loggerFactory = context.HttpContext.RequestServices.GetRequiredService<ILoggerFactory>();
                var logger = loggerFactory.CreateLogger("RateLimiting");
                var remoteIp = context.HttpContext.Connection.RemoteIpAddress?.ToString() ?? "unknown";
                var path = context.HttpContext.Request.Path.Value ?? "/";
                logger.LogWarning("Rate limit exceeded for IP {RemoteIp} on path {Path}", remoteIp, path);

                await context.HttpContext.Response.WriteAsJsonAsync(new
                {
                    message = "Rate limit exceeded. Please try again later.",
                    retryAfter = 60
                });
            };
        });

        return services;
    }
}
