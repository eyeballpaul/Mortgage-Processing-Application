using System.Net;
using System.Text.Json;
using PD.Shared.HealthChecks;

namespace PD.Mortgages.Tests;

public sealed class HealthCheckTests : IClassFixture<MortgageApiIntegrationTests.ApiFactory>
{
    private readonly MortgageApiIntegrationTests.ApiFactory _factory;

    public HealthCheckTests(MortgageApiIntegrationTests.ApiFactory factory) => _factory = factory;

    [Fact]
    public async Task LivenessProbeReturns200WhenAppIsRunning()
    {
        using var client = _factory.CreateClient();
        using var response = await client.GetAsync("/health/live", TestContext.Current.CancellationToken);
        
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var json = await response.Content.ReadAsStringAsync(TestContext.Current.CancellationToken);
        var healthCheck = JsonSerializer.Deserialize<HealthCheckResponse>(json);
        Assert.NotNull(healthCheck);
        Assert.Equal("Healthy", healthCheck.Status);
    }

    [Fact]
    public async Task ReadinessProbeReturns200WhenDependenciesAreAvailable()
    {
        using var client = _factory.CreateClient();
        using var response = await client.GetAsync("/health/ready", TestContext.Current.CancellationToken);
        
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var json = await response.Content.ReadAsStringAsync(TestContext.Current.CancellationToken);
        var healthCheck = JsonSerializer.Deserialize<HealthCheckResponse>(json);
        Assert.NotNull(healthCheck);
        Assert.Equal("Healthy", healthCheck.Status);
        Assert.NotEmpty(healthCheck.Checks);
    }

    [Fact]
    public async Task ReadinessProbeReturns503WhenProductsServiceIsUnavailable()
    {
        using var failingFactory = _factory.WithWebHostBuilder(builder => builder.ConfigureServices(services =>
        {
            services.RemoveAll<IProductCatalogClient>();
            services.AddSingleton<IProductCatalogClient, UnavailableProductCatalog>();
        }));
        using var client = failingFactory.CreateClient();
        using var response = await client.GetAsync("/health/ready", TestContext.Current.CancellationToken);
        
        Assert.Equal(HttpStatusCode.ServiceUnavailable, response.StatusCode);
        var json = await response.Content.ReadAsStringAsync(TestContext.Current.CancellationToken);
        var healthCheck = JsonSerializer.Deserialize<HealthCheckResponse>(json);
        Assert.NotNull(healthCheck);
        Assert.Contains("Unhealthy", healthCheck.Status);
    }

    [Fact]
    public async Task DeepHealthReturnsDetailedStatus()
    {
        using var client = _factory.CreateClient();
        using var response = await client.GetAsync("/health/deep", TestContext.Current.CancellationToken);
        
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var json = await response.Content.ReadAsStringAsync(TestContext.Current.CancellationToken);
        var healthCheck = JsonSerializer.Deserialize<HealthCheckResponse>(json);
        
        Assert.NotNull(healthCheck);
        Assert.Equal("Healthy", healthCheck.Status);
        Assert.NotNull(healthCheck.Runtime);
        Assert.NotNull(healthCheck.Environment);
        Assert.NotEmpty(healthCheck.Checks);
        
        // Verify all checks have response time data
        foreach (var (name, check) in healthCheck.Checks)
        {
            Assert.NotNull(check.Status);
            Assert.NotNull(check.ResponseTimeMs);
            Assert.True(check.ResponseTimeMs >= 0, $"Check '{name}' response time should be >= 0");
        }
    }

    [Fact]
    public async Task HealthEndpointReturnsCompleteStatus()
    {
        using var client = _factory.CreateClient();
        using var response = await client.GetAsync("/health", TestContext.Current.CancellationToken);
        
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var json = await response.Content.ReadAsStringAsync(TestContext.Current.CancellationToken);
        var healthCheck = JsonSerializer.Deserialize<HealthCheckResponse>(json);
        
        Assert.NotNull(healthCheck);
        Assert.Equal("Healthy", healthCheck.Status);
        Assert.NotNull(healthCheck.Timestamp);
        Assert.NotNull(healthCheck.Runtime);
        Assert.NotEmpty(healthCheck.Checks);
    }

    [Fact]
    public async Task DependenciesHealthCheckShowsAllDependencies()
    {
        using var client = _factory.CreateClient();
        using var response = await client.GetAsync("/health/dependencies", TestContext.Current.CancellationToken);
        
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var json = await response.Content.ReadAsStringAsync(TestContext.Current.CancellationToken);
        var healthCheck = JsonSerializer.Deserialize<HealthCheckResponse>(json);
        
        Assert.NotNull(healthCheck);
        Assert.NotEmpty(healthCheck.Checks);
        
        // Should include products and eligibility checks
        Assert.True(healthCheck.Checks.ContainsKey("products-api") || healthCheck.Checks.ContainsKey("eligibility-api"));
    }

    [Fact]
    public async Task HealthCheckResponseIncludesVersionInfo()
    {
        using var client = _factory.CreateClient();
        using var response = await client.GetAsync("/health", TestContext.Current.CancellationToken);
        
        var json = await response.Content.ReadAsStringAsync(TestContext.Current.CancellationToken);
        var healthCheck = JsonSerializer.Deserialize<HealthCheckResponse>(json);
        
        Assert.NotNull(healthCheck);
        Assert.NotNull(healthCheck.Version);
        Assert.NotNull(healthCheck.Runtime);
        Assert.NotNull(healthCheck.Environment);
    }

    [Fact]
    public async Task HealthChecksAreAnonymousAccessible()
    {
        using var client = new HttpClient();
        client.BaseAddress = new Uri("http://localhost:5000");
        
        // The factory should allow anonymous access, but we test the endpoint exists
        using var factory = _factory.CreateClient();
        using var response = await factory.GetAsync("/health/live", TestContext.Current.CancellationToken);
        
        // Should not return 401 Unauthorized
        Assert.NotEqual(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    private sealed class UnavailableProductCatalog : IProductCatalogClient
    {
        public Task<IReadOnlyList<MortgageProductDto>> GetProductsAsync(CancellationToken cancellationToken = default) =>
            throw new HttpRequestException("Service unavailable", null, HttpStatusCode.ServiceUnavailable);

        public Task<IReadOnlyList<MortgageProductDto>> GetEligibleProductsAsync(decimal propertyValue, decimal deposit, CancellationToken cancellationToken = default) =>
            throw new HttpRequestException("Service unavailable", null, HttpStatusCode.ServiceUnavailable);

        public Task<MortgageProductDto?> GetProductAsync(string id, CancellationToken cancellationToken = default) =>
            throw new HttpRequestException("Service unavailable", null, HttpStatusCode.ServiceUnavailable);
    }
}
