using System.Security.Cryptography;

namespace PD.Mortgages.Customer.Web.Security;

public sealed class OperatorHealthCheckKey
{
    private readonly byte[]? key;

    public OperatorHealthCheckKey(IConfiguration configuration, ILogger<OperatorHealthCheckKey> logger)
    {
        var configuredKey = configuration["HealthChecks:OperatorKey"];
        if (string.IsNullOrEmpty(configuredKey))
        {
            logger.LogWarning("Customer dependency checks are disabled because HealthChecks:OperatorKey is not configured.");
            return;
        }

        if (!IsValidKey(configuredKey))
        {
            throw new InvalidOperationException("HealthChecks:OperatorKey must be 32 random bytes encoded as 64 hexadecimal characters.");
        }

        key = Convert.FromHexString(configuredKey);
    }

    public async Task InvokeAsync(HttpContext context, RequestDelegate next)
    {
        context.Response.Headers.CacheControl = "no-store";
        if (key is null)
        {
            context.Response.StatusCode = StatusCodes.Status503ServiceUnavailable;
            await context.Response.WriteAsync("Operator health checks are not configured.");
            return;
        }

        var supplied = context.Request.Headers["X-Operator-Key"];
        if (supplied.Count != 1 || supplied[0] is not { } value || !IsValidKey(value) ||
            !CryptographicOperations.FixedTimeEquals(key, Convert.FromHexString(value)))
        {
            context.Response.StatusCode = StatusCodes.Status403Forbidden;
            return;
        }

        await next(context);
    }

    private static bool IsValidKey(string value) =>
        value.Length == 64 && value.All(Uri.IsHexDigit);
}
