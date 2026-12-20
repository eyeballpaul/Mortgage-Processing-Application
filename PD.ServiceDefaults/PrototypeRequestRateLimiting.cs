using System.Threading.RateLimiting;
using Microsoft.AspNetCore.RateLimiting;

namespace PD.ServiceDefaults;

public static class PrototypeRequestRateLimiting
{
    public static void Configure(RateLimiterOptions options)
    {
        options.RejectionStatusCode = StatusCodes.Status429TooManyRequests;
        options.GlobalLimiter = PartitionedRateLimiter.Create<HttpContext, string>(context =>
        {
            if (context.Request.Path.Equals("/health/live", StringComparison.OrdinalIgnoreCase) ||
                context.Request.Path.Equals("/health/ready", StringComparison.OrdinalIgnoreCase))
            {
                return RateLimitPartition.GetNoLimiter("probes");
            }

            return RateLimitPartition.GetFixedWindowLimiter("replica", _ => new FixedWindowRateLimiterOptions
            {
                PermitLimit = 300,
                Window = TimeSpan.FromMinutes(1),
                QueueLimit = 0
            });
        });
    }
}
