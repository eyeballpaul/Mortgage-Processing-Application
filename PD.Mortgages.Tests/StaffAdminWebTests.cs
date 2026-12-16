using System.Net;
using System.Security.Claims;
using System.Text.Encodings.Web;
using System.Text.RegularExpressions;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.FileProviders;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Logging.Abstractions;
using Microsoft.Extensions.Options;
using PD.Mortgages.Staff.Web.Controllers;
using PD.Mortgages.Staff.Web.Security;

namespace PD.Mortgages.Tests;

public sealed class StaffAdminWebTests
{
    private const string Key = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";

    [Theory]
    [InlineData("staff")]
    [InlineData("admin")]
    [InlineData("missing-object")]
    [InlineData("missing-tenant")]
    public async Task AdminAreaRequiresBothRolesAndStaffClaims(string role)
    {
        var transport = new HealthHandler();
        using var factory = CreateFactory(transport);
        using var client = factory.CreateClient(new WebApplicationFactoryClientOptions { AllowAutoRedirect = false });
        client.DefaultRequestHeaders.Add("X-Test-Role", role);

        Assert.Equal(HttpStatusCode.Forbidden, (await client.GetAsync("/admin", TestContext.Current.CancellationToken)).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await client.PostAsync("/admin/customer-health", null, TestContext.Current.CancellationToken)).StatusCode);
        Assert.Equal(0, transport.Requests);
        var page = await client.GetStringAsync("/account/access-denied", TestContext.Current.CancellationToken);
        Assert.DoesNotContain(">Admin</a>", page);
    }

    [Fact]
    public async Task AnonymousUserCannotOpenAdminArea()
    {
        using var factory = CreateFactory(new HealthHandler());
        using var client = factory.CreateClient(new WebApplicationFactoryClientOptions { AllowAutoRedirect = false });
        client.DefaultRequestHeaders.Add("X-Test-Role", "anonymous");
        Assert.Equal(HttpStatusCode.Unauthorized, (await client.GetAsync("/admin", TestContext.Current.CancellationToken)).StatusCode);
    }

    [Fact]
    public async Task AdminCanRunCustomerCheckWithoutExposingKey()
    {
        var transport = new HealthHandler();
        using var factory = CreateFactory(transport);
        using var client = factory.CreateClient();
        client.DefaultRequestHeaders.Add("X-Test-Role", "both");
        var page = await client.GetStringAsync("/admin", TestContext.Current.CancellationToken);
        Assert.Contains("Administration", page);
        Assert.Contains(">Admin</a>", page);
        Assert.DoesNotContain(Key, page);
        Assert.Equal(0, transport.Requests);
        Assert.Equal(HttpStatusCode.BadRequest, (await client.PostAsync("/admin/customer-health", null, TestContext.Current.CancellationToken)).StatusCode);

        var token = Regex.Match(page, "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;
        using var response = await client.PostAsync("/admin/customer-health",
            new FormUrlEncodedContent([new("__RequestVerificationToken", token)]), TestContext.Current.CancellationToken);
        var result = await response.Content.ReadAsStringAsync(TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        Assert.Contains("customer deep health check passed", result);
        Assert.DoesNotContain(Key, result);
        Assert.True(response.Headers.CacheControl?.NoStore);
        Assert.Equal(1, transport.Requests);
        Assert.Equal("https://customer.env.azurecontainerapps.io/health/deep", transport.Uri);
        Assert.Equal(Key, transport.Key);
    }

    [Fact]
    public async Task AdminCanRunLocalCustomerCheck()
    {
        var transport = new HealthHandler();
        using var factory = CreateFactory(transport, host: "", localBaseUrl: "https://localhost:7136/");
        using var client = factory.CreateClient();
        client.DefaultRequestHeaders.Add("X-Test-Role", "both");
        var page = await client.GetStringAsync("/admin", TestContext.Current.CancellationToken);
        var token = Regex.Match(page, "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;
        using var response = await client.PostAsync("/admin/customer-health",
            new FormUrlEncodedContent([new("__RequestVerificationToken", token)]), TestContext.Current.CancellationToken);
        var result = await response.Content.ReadAsStringAsync(TestContext.Current.CancellationToken);

        Assert.Contains("customer deep health check passed", result);
        Assert.DoesNotContain(Key, result);
        Assert.Equal("https://localhost:7136/health/deep", transport.Uri);
        Assert.Equal(Key, transport.Key);
    }

    [Theory]
    [InlineData("", Key, "not configured")]
    [InlineData("evil.example.com", Key, "misconfigured")]
    [InlineData("customer.env.azurecontainerapps.io:443", Key, "misconfigured")]
    [InlineData("https://customer.env.azurecontainerapps.io", Key, "misconfigured")]
    [InlineData("customer.env.azurecontainerapps.io", "invalid", "misconfigured")]
    public async Task InvalidConfigurationNeverSendsKey(string host, string key, string expected)
    {
        var transport = new HealthHandler();
        using var factory = CreateFactory(transport, host, key);
        using var client = factory.CreateClient();
        client.DefaultRequestHeaders.Add("X-Test-Role", "both");
        var page = await client.GetStringAsync("/admin", TestContext.Current.CancellationToken);
        var token = Regex.Match(page, "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;
        var response = await client.PostAsync("/admin/customer-health",
            new FormUrlEncodedContent([new("__RequestVerificationToken", token)]), TestContext.Current.CancellationToken);

        Assert.Contains(expected, await response.Content.ReadAsStringAsync(TestContext.Current.CancellationToken));
        Assert.Equal(0, transport.Requests);
    }

    [Theory]
    [InlineData(HttpStatusCode.Forbidden, "403")]
    [InlineData(HttpStatusCode.ServiceUnavailable, "503")]
    [InlineData(HttpStatusCode.TooManyRequests, "429")]
    [InlineData(HttpStatusCode.Redirect, "302")]
    public async Task CustomerFailuresAreVisible(HttpStatusCode status, string expected)
    {
        var transport = new HealthHandler { Status = status };
        using var factory = CreateFactory(transport);
        using var client = factory.CreateClient();
        client.DefaultRequestHeaders.Add("X-Test-Role", "both");
        var page = await client.GetStringAsync("/admin", TestContext.Current.CancellationToken);
        var token = Regex.Match(page, "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;
        var response = await client.PostAsync("/admin/customer-health",
            new FormUrlEncodedContent([new("__RequestVerificationToken", token)]), TestContext.Current.CancellationToken);
        var result = await response.Content.ReadAsStringAsync(TestContext.Current.CancellationToken);

        Assert.Contains(expected, result);
        Assert.DoesNotContain(Key, result);
        Assert.Equal(1, transport.Requests);
    }

    [Fact]
    public void CustomerClientDoesNotFollowRedirects()
    {
        using var factory = CreateFactory(null);
        using var handler = factory.Services.GetRequiredService<IHttpMessageHandlerFactory>().CreateHandler(nameof(CustomerHealthCheck));
        HttpMessageHandler current = handler;
        while (current is DelegatingHandler delegating && delegating.InnerHandler is not null)
            current = delegating.InnerHandler;
        Assert.False(Assert.IsType<HttpClientHandler>(current).AllowAutoRedirect);
    }

    [Fact]
    public async Task ConnectionFailureIsReported()
    {
        var transport = new HealthHandler { Fail = true };
        using var factory = CreateFactory(transport);
        using var client = factory.CreateClient();
        client.DefaultRequestHeaders.Add("X-Test-Role", "both");
        var page = await client.GetStringAsync("/admin", TestContext.Current.CancellationToken);
        var token = Regex.Match(page, "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;
        var response = await client.PostAsync("/admin/customer-health",
            new FormUrlEncodedContent([new("__RequestVerificationToken", token)]), TestContext.Current.CancellationToken);
        Assert.Contains("could not connect", await response.Content.ReadAsStringAsync(TestContext.Current.CancellationToken));
    }

    [Theory]
    [InlineData("Development", "https://localhost:7136/", true)]
    [InlineData("Production", "https://localhost:7136/", false)]
    [InlineData("Development", "http://localhost:7136/", false)]
    [InlineData("Development", "https://localhost.example.com:7136/", false)]
    [InlineData("Development", "https://localhost:7136/other", false)]
    [InlineData("Development", "https://localhost:7136/?redirect=elsewhere", false)]
    [InlineData("Development", "https://user@localhost:7136/", false)]
    public async Task LocalCustomerCheckOnlyUsesDevelopmentHttpsLocalhost(string environmentName, string localUrl, bool allowed)
    {
        var transport = new HealthHandler();
        using var client = new HttpClient(transport);
        var configuration = new ConfigurationBuilder().AddInMemoryCollection(new Dictionary<string, string?>
        {
            ["CustomerHealth:LocalBaseUrl"] = localUrl,
            ["CustomerHealth:OperatorKey"] = Key
        }).Build();
        var check = new CustomerHealthCheck(client, configuration,
            new TestEnvironment { EnvironmentName = environmentName }, NullLogger<CustomerHealthCheck>.Instance);

        var result = await check.RunAsync(TestContext.Current.CancellationToken);

        if (allowed)
        {
            Assert.Contains("passed", result);
            Assert.Equal(1, transport.Requests);
            Assert.Equal("https://localhost:7136/health/deep", transport.Uri);
            Assert.Equal(Key, transport.Key);
        }
        else
        {
            Assert.Contains("misconfigured", result);
            Assert.Equal(0, transport.Requests);
        }
    }

    private static WebApplicationFactory<AdminController> CreateFactory(HealthHandler? transport,
        string host = "customer.env.azurecontainerapps.io", string key = Key, string? localBaseUrl = null) =>
        new WebApplicationFactory<AdminController>().WithWebHostBuilder(builder =>
        {
            builder.UseEnvironment("Development");
            builder.UseSetting("AzureAd:TenantId", "11111111-1111-1111-1111-111111111111");
            builder.UseSetting("AzureAd:ClientId", "22222222-2222-2222-2222-222222222222");
            builder.UseSetting("AzureAd:ClientSecret", "test-secret");
            builder.UseSetting("MortgageApi:BaseUrl", "https://localhost:7270/");
            builder.UseSetting("MortgageApi:Scope", "api://22222222-2222-2222-2222-222222222222/Mortgage.Staff");
            builder.ConfigureAppConfiguration((_, config) => config.AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["AzureAd:TenantId"] = "11111111-1111-1111-1111-111111111111",
                ["AzureAd:ClientId"] = "22222222-2222-2222-2222-222222222222",
                ["AzureAd:ClientSecret"] = "test-secret",
                ["MortgageApi:BaseUrl"] = "https://localhost:7270/",
                ["MortgageApi:Scope"] = "api://22222222-2222-2222-2222-222222222222/Mortgage.Staff",
                ["CustomerHealth:Host"] = host,
                ["CustomerHealth:LocalBaseUrl"] = localBaseUrl,
                ["CustomerHealth:OperatorKey"] = key
            }));
            builder.ConfigureServices(services =>
            {
                services.AddAuthentication(options =>
                {
                    options.DefaultAuthenticateScheme = "Test";
                    options.DefaultChallengeScheme = "Test";
                    options.DefaultForbidScheme = "Test";
                }).AddScheme<AuthenticationSchemeOptions, TestAuth>("Test", _ => { });
                if (transport is not null)
                    services.AddHttpClient<CustomerHealthCheck>().ConfigurePrimaryHttpMessageHandler(() => transport);
            });
        });

    private sealed class TestAuth(IOptionsMonitor<AuthenticationSchemeOptions> options, ILoggerFactory logger, UrlEncoder encoder)
        : AuthenticationHandler<AuthenticationSchemeOptions>(options, logger, encoder)
    {
        protected override Task<AuthenticateResult> HandleAuthenticateAsync()
        {
            var role = Request.Headers["X-Test-Role"].ToString();
            if (role == "anonymous") return Task.FromResult(AuthenticateResult.NoResult());
            var claims = new List<Claim>();
            if (role != "missing-tenant") claims.Add(new(StaffAuthorization.TenantIdClaim, "tenant"));
            if (role != "missing-object") claims.Add(new(StaffAuthorization.ObjectIdClaim, "employee"));
            if (role != "admin") claims.Add(new(ClaimTypes.Role, StaffAuthorization.StaffRole));
            if (role != "staff") claims.Add(new(ClaimTypes.Role, StaffAuthorization.AdminRole));
            var principal = new ClaimsPrincipal(new ClaimsIdentity(claims, Scheme.Name));
            return Task.FromResult(AuthenticateResult.Success(new AuthenticationTicket(principal, Scheme.Name)));
        }
    }

    private sealed class TestEnvironment : IHostEnvironment
    {
        public string EnvironmentName { get; set; } = "Development";
        public string ApplicationName { get; set; } = "StaffAdminTests";
        public string ContentRootPath { get; set; } = "/";
        public IFileProvider ContentRootFileProvider { get; set; } = new NullFileProvider();
    }

    private sealed class HealthHandler : HttpMessageHandler
    {
        public int Requests { get; private set; }
        public string? Uri { get; private set; }
        public string? Key { get; private set; }
        public HttpStatusCode Status { get; init; } = HttpStatusCode.OK;
        public bool Fail { get; init; }

        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            Requests++;
            Uri = request.RequestUri?.ToString();
            Key = request.Headers.GetValues("X-Operator-Key").Single();
            if (Fail) throw new HttpRequestException("Connection failed");
            return Task.FromResult(new HttpResponseMessage(Status));
        }
    }
}
