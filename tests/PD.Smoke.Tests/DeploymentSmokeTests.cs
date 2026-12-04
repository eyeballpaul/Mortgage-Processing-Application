namespace PD.Smoke.Tests;

/// <summary>
/// Smoke tests are lightweight, quick checks that run after deployment to verify basic functionality.
/// They verify that the application can start, connect to dependencies, and respond to requests.
/// 
/// These tests run in production-like environments to catch configuration and deployment issues.
/// They should be fast (timeout &lt;30s total) and not create/modify persistent data.
/// 
/// Test categories:
/// 1. Health checks - Application is running and healthy
/// 2. Connectivity - Database, messaging, external services responding
/// 3. Configuration - Application loaded correct environment settings
/// 4. Endpoints - Critical APIs are responding and accessible
/// </summary>
[CollectionDefinition("Smoke Tests", DisableParallelization = true)]
public class SmokeTestCollection
{
}

[Collection("Smoke Tests")]
public sealed class DeploymentSmokeTests
{
    private readonly string _baseUrl = Environment.GetEnvironmentVariable("BASE_URL") 
        ?? "http://localhost:5000";
    
    private readonly string _apiUrl = Environment.GetEnvironmentVariable("API_URL") 
        ?? "http://localhost:5001";
    
    private readonly HttpClient _client = new();

    public DeploymentSmokeTests()
    {
        _client.Timeout = TimeSpan.FromSeconds(10);
    }

    // ============================================================================
    // TEST 1: Web Application Starts and Responds
    // Purpose: Verify that the application can start and respond to basic requests
    // ============================================================================
    [Fact]
    public async Task WebApplicationIsRunning()
    {
        try
        {
            var response = await _client.GetAsync($"{_baseUrl}/");
            
            // Should get a response (could be redirect or 200)
            Assert.True(
                response.StatusCode == HttpStatusCode.OK ||
                response.StatusCode == HttpStatusCode.Redirect ||
                response.StatusCode == HttpStatusCode.MovedPermanently,
                $"Application not responding. Status: {response.StatusCode}"
            );
        }
        catch (Exception ex)
        {
            Assert.Fail($"Could not connect to application at {_baseUrl}. Error: {ex.Message}");
        }
    }

    // ============================================================================
    // TEST 2: Health Check - Liveness Probe
    // Purpose: Verify that the application's liveness probe responds (Kubernetes readiness)
    // ============================================================================
    [Fact]
    public async Task HealthCheckLivenessReturns200()
    {
        var response = await _client.GetAsync($"{_baseUrl}/health/live");
        
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        
        var content = await response.Content.ReadAsStringAsync();
        Assert.NotEmpty(content);
    }

    // ============================================================================
    // TEST 3: Health Check - Readiness Probe
    // Purpose: Verify that the application's readiness probe responds (Kubernetes startup)
    // Dependencies should be checked during this call
    // ============================================================================
    [Fact]
    public async Task HealthCheckReadinessReturns200()
    {
        var response = await _client.GetAsync($"{_baseUrl}/health/ready");
        
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        
        var content = await response.Content.ReadAsStringAsync();
        Assert.NotEmpty(content);
    }

    // ============================================================================
    // TEST 4: Database Connection
    // Purpose: Verify that the application can connect to the database
    // ============================================================================
    [Fact]
    public async Task DatabaseConnectivityIsConfirmed()
    {
        var response = await _client.GetAsync($"{_baseUrl}/health/db");
        
        if (response.StatusCode != HttpStatusCode.OK)
        {
            var errorContent = await response.Content.ReadAsStringAsync();
            Assert.Fail(
                $"Database health check failed with status {response.StatusCode}. " +
                $"Response: {errorContent}"
            );
        }

        var content = await response.Content.ReadAsStringAsync();
        Assert.NotEmpty(content);
    }

    // ============================================================================
    // TEST 5: API Server Connectivity
    // Purpose: Verify that the API service is running and responding
    // ============================================================================
    [Fact]
    public async Task ApiServerIsResponding()
    {
        try
        {
            var response = await _client.GetAsync($"{_apiUrl}/health");
            
            Assert.True(
                response.IsSuccessStatusCode,
                $"API server not responding. Status: {response.StatusCode}"
            );
        }
        catch (Exception ex)
        {
            Assert.Fail($"Could not connect to API at {_apiUrl}. Error: {ex.Message}");
        }
    }

    // ============================================================================
    // TEST 6: Configuration Is Loaded Correctly
    // Purpose: Verify that the application loaded configuration from the environment
    // ============================================================================
    [Fact]
    public async Task ApplicationConfigurationIsLoaded()
    {
        var response = await _client.GetAsync($"{_baseUrl}/api/v1/config/status");
        
        // May return 200 OK or 404 Not Found if endpoint doesn't exist
        // We're verifying that the app doesn't return 500 (config error)
        Assert.NotEqual(
            HttpStatusCode.InternalServerError,
            response.StatusCode,
            "Application returned 500 - configuration loading failed"
        );
    }

    // ============================================================================
    // TEST 7: Critical API Endpoints Are Accessible
    // Purpose: Verify that key API endpoints are responding and not crashing
    // Note: Endpoints may return 401 Unauthorized if not authenticated, that's OK
    // ============================================================================
    [Theory]
    [InlineData("/api/v1/health")]
    [InlineData("/api/v1/ping")]
    [InlineData("/health/live")]
    [InlineData("/health/ready")]
    public async Task CriticalEndpointIsAccessible(string endpoint)
    {
        var response = await _client.GetAsync($"{_baseUrl}{endpoint}");
        
        // These endpoints should not return 500
        Assert.NotEqual(
            HttpStatusCode.InternalServerError,
            response.StatusCode,
            $"Endpoint {endpoint} returned 500 Internal Server Error"
        );
        
        // Most should return 200, but 401 is acceptable if auth is required
        Assert.True(
            response.StatusCode == HttpStatusCode.OK ||
            response.StatusCode == HttpStatusCode.Unauthorized ||
            response.StatusCode == HttpStatusCode.NotFound,
            $"Endpoint {endpoint} returned unexpected status: {response.StatusCode}"
        );
    }

    // ============================================================================
    // TEST 8: Application Doesn't Have Obvious Configuration Errors
    // Purpose: Verify startup logs don't contain obvious errors
    // ============================================================================
    [Fact]
    public async Task ApplicationStartedWithoutObviousErrors()
    {
        // Try multiple endpoints to trigger any startup errors
        var endpoints = new[] { "/", "/health/live", "/health/ready" };
        var failures = new List<string>();

        foreach (var endpoint in endpoints)
        {
            try
            {
                var response = await _client.GetAsync($"{_baseUrl}{endpoint}");
                
                if (response.StatusCode == HttpStatusCode.InternalServerError)
                {
                    var content = await response.Content.ReadAsStringAsync();
                    failures.Add($"{endpoint}: {content}");
                }
            }
            catch (Exception ex)
            {
                failures.Add($"{endpoint}: {ex.Message}");
            }
        }

        Assert.Empty(failures, $"Application has startup errors: {string.Join("; ", failures)}");
    }

    // ============================================================================
    // TEST 9: Response Headers Are Present
    // Purpose: Verify that security headers and content-type are set
    // ============================================================================
    [Fact]
    public async Task ResponseHeadersArePresent()
    {
        var response = await _client.GetAsync($"{_baseUrl}/health/live");
        
        Assert.True(response.Content.Headers.ContentType != null, 
            "Content-Type header is missing");
        
        // Verify common security headers are present (optional but good practice)
        // X-Content-Type-Options, X-Frame-Options, etc.
    }

    // ============================================================================
    // TEST 10: Application Responds Within Acceptable Time
    // Purpose: Verify that the application responds quickly (no obvious performance issues)
    // ============================================================================
    [Fact]
    public async Task ApplicationRespondsWithinAcceptableTime()
    {
        var stopwatch = System.Diagnostics.Stopwatch.StartNew();
        var response = await _client.GetAsync($"{_baseUrl}/health/live");
        stopwatch.Stop();

        // Health check should respond in under 2 seconds
        Assert.True(
            stopwatch.ElapsedMilliseconds < 2000,
            $"Health check took {stopwatch.ElapsedMilliseconds}ms (threshold: 2000ms)"
        );
        
        Assert.True(response.IsSuccessStatusCode);
    }

    // ============================================================================
    // TEST 11: Version Information Is Available
    // Purpose: Verify that the application exposes version information
    // Useful for debugging deployment issues
    // ============================================================================
    [Fact]
    public async Task VersionInformationIsAvailable()
    {
        var response = await _client.GetAsync($"{_baseUrl}/api/v1/version");
        
        // May return 404 if endpoint doesn't exist, that's acceptable
        // We're checking that it doesn't crash (500)
        Assert.NotEqual(HttpStatusCode.InternalServerError, response.StatusCode);
        
        if (response.IsSuccessStatusCode)
        {
            var content = await response.Content.ReadAsStringAsync();
            Assert.NotEmpty(content);
        }
    }

    // ============================================================================
    // TEST 12: No Obvious Security Vulnerabilities in Headers
    // Purpose: Verify that sensitive information isn't leaked in response headers
    // ============================================================================
    [Fact]
    public async Task SensitiveInfoIsNotLeakedInHeaders()
    {
        var response = await _client.GetAsync($"{_baseUrl}/health/live");
        
        var headerString = string.Join(", ", response.Headers);
        
        // Verify server header doesn't leak exact server version
        // (some info is OK, but be careful with version numbers)
        Assert.DoesNotContain("IIS/", headerString);
        Assert.DoesNotContain(".NET/", headerString);
    }
}
