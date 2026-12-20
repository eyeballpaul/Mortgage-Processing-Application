using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Diagnostics.HealthChecks;
using Microsoft.Extensions.Hosting;
using PD.Mortgages.Abstractions.Services;

namespace PD.Mortgages.Client;

public static class MortgageClientRegistration
{
    public static void AddMortgageApiClient(this IServiceCollection services, IConfiguration configuration, IHostEnvironment environment)
    {
        if (!Uri.TryCreate(configuration["MortgageApi:BaseUrl"], UriKind.Absolute, out var address) ||
            (address.Scheme != Uri.UriSchemeHttps && !(environment.IsDevelopment() && address.IsLoopback && address.Scheme == Uri.UriSchemeHttp)))
        {
            throw new InvalidOperationException("MortgageApi:BaseUrl must be an HTTPS address (HTTP loopback is allowed in Development).");
        }
        if (string.IsNullOrWhiteSpace(configuration["MortgageApi:Scope"]))
        {
            throw new InvalidOperationException("MortgageApi:Scope is required.");
        }

        var standardBudget = TimeSpan.FromSeconds(30);
        Configure(services.AddHttpClient<IMortgageApplicationService, MortgageApiClient>(), address, standardBudget);
        Configure(services.AddHttpClient<IMortgageCorrectionService, MortgageApiClient>(), address, standardBudget);
        Configure(services.AddHttpClient<ICustomerAccountService, MortgageApiClient>(), address, standardBudget);
        Configure(services.AddHttpClient<IMortgageDocumentReviewService, MortgageApiClient>(), address, standardBudget);
        // Document analysis waits for the API's own polling of Azure Document Intelligence.
        Configure(services.AddHttpClient<IMortgageDocumentAnalysisService, MortgageApiClient>(), address, TimeSpan.FromSeconds(150));
        Configure(services.AddHttpClient("MortgageApiHealth"), address, TimeSpan.FromSeconds(90));
    }

    private static void Configure(IHttpClientBuilder builder, Uri address, TimeSpan requestBudget) =>
        builder.ConfigureHttpClient(client =>
        {
            client.BaseAddress = address;
            client.Timeout = requestBudget;
        }).AddMortgageApiResilience(requestBudget);
}

public sealed class MortgageApiHealthCheck(IHttpClientFactory factory) : IHealthCheck
{
    public async Task<HealthCheckResult> CheckHealthAsync(HealthCheckContext context, CancellationToken cancellationToken = default)
    {
        using var response = await factory.CreateClient("MortgageApiHealth").GetAsync("health/deep", cancellationToken);
        return response.IsSuccessStatusCode
            ? HealthCheckResult.Healthy()
            : HealthCheckResult.Unhealthy("The Mortgage API is not ready.");
    }

}

public sealed class MortgageDependencyHealthCheck(IHttpClientFactory factory) : IHealthCheck
{
    public async Task<HealthCheckResult> CheckHealthAsync(HealthCheckContext context, CancellationToken cancellationToken = default)
    {
        using var response = await factory.CreateClient("MortgageApiHealth").GetAsync("health/dependencies", cancellationToken);
        return response.IsSuccessStatusCode
            ? HealthCheckResult.Healthy()
            : HealthCheckResult.Unhealthy("The Mortgage API dependency check failed.");
    }
}
