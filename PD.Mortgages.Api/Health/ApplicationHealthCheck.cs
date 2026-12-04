using Microsoft.Extensions.Diagnostics.HealthChecks;
using PD.Mortgages.Domain.Repositories;

namespace PD.Mortgages.Api.Health;

public sealed class ApplicationHealthCheck(IMortgageApplicationRepository repository) : IHealthCheck
{
    public async Task<HealthCheckResult> CheckHealthAsync(HealthCheckContext context, CancellationToken cancellationToken = default)
    {
        try
        {
            await repository.GetByIdAsync(Guid.Empty, cancellationToken);
            return HealthCheckResult.Healthy("Database connectivity verified.");
        }
        catch (OperationCanceledException)
        {
            return HealthCheckResult.Unhealthy("Health check timed out.", null);
        }
        catch (Exception ex)
        {
            return HealthCheckResult.Unhealthy("Failed to verify database connectivity.", ex);
        }
    }
}
