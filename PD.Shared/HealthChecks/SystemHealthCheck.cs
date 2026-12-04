using Microsoft.Extensions.Diagnostics.HealthChecks;

namespace PD.Shared.HealthChecks;

public sealed class SystemHealthCheck : IHealthCheck
{
    private readonly DateTime _startTime = DateTime.UtcNow;

    public Task<HealthCheckResult> CheckHealthAsync(
        HealthCheckContext context,
        CancellationToken cancellationToken = default)
    {
        var memoryData = GC.GetMemoryInfo();
        var heapSizeMB = memoryData.HeapSizeBytes / (1024 * 1024);
        var totalMemoryMB = GC.GetTotalMemory(false) / (1024 * 1024);

        var details = new Dictionary<string, object>
        {
            { "heapSizeMB", heapSizeMB },
            { "totalMemoryMB", totalMemoryMB },
            { "runtime", System.Runtime.InteropServices.RuntimeInformation.FrameworkDescription },
            { "processId", Environment.ProcessId },
            { "uptimeSeconds", (DateTime.UtcNow - _startTime).TotalSeconds }
        };

        var status = heapSizeMB > 1500
            ? HealthStatus.Degraded
            : HealthStatus.Healthy;

        return Task.FromResult(HealthCheckResult.Healthy(null, details));
    }
}
