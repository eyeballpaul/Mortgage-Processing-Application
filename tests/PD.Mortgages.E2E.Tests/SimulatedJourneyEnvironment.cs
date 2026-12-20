extern alias customerweb;
extern alias eligibility;
extern alias mortgageapi;
extern alias staffweb;

using System.Collections.Concurrent;
using System.Net;
using System.Security.Claims;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using System.Text.Encodings.Web;
using System.Text.RegularExpressions;
using Microsoft.Data.SqlClient;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.AspNetCore.Authentication.OpenIdConnect;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Hosting.Server;
using Microsoft.AspNetCore.Hosting.Server.Features;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.DependencyInjection.Extensions;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;
using Microsoft.IdentityModel.Protocols;
using Microsoft.IdentityModel.Protocols.OpenIdConnect;
using PD.Mortgages.Abstractions.Services;
using PD.Mortgages.Application.Services;
using PD.Mortgages.Client;

namespace PD.Mortgages.E2E.Tests;

internal sealed class SimulatedJourneyEnvironment : IAsyncDisposable
{
    public const string OtherCustomerHeader = "X-E2E-Other-Customer";

    private readonly List<IAsyncDisposable> _hosts = [];
    private readonly X509Certificate2 _certificate = CreateCertificate();
    private Uri _apiUrl = null!;
    private string _developmentKey = null!;
    private string? _documentRoot;
    private string _tenant = null!;
    private string _otherCustomer = null!;
    private readonly SubmissionResponseLoss _submissionResponseLoss = new();

    public Uri CustomerUrl { get; private set; } = null!;
    public Uri StaffUrl { get; private set; } = null!;

    public static string CreateIsolatedSqlConnection(string sqlConnection)
    {
        var builder = ValidateSqlConnection(sqlConnection);
        builder.InitialCatalog = $"mortgage_browser_test_{Guid.NewGuid():N}";
        return builder.ConnectionString;
    }

    public static async Task<SimulatedJourneyEnvironment> StartAsync(
        string? sqlConnection = null, bool loseSubmissionResponse = false)
    {
        var environment = new SimulatedJourneyEnvironment();
        try
        {
            environment.Start(sqlConnection, loseSubmissionResponse);
            return environment;
        }
        catch
        {
            await environment.DisposeAsync();
            throw;
        }
    }

    private void Start(string? sqlConnection, bool loseSubmissionResponse)
    {
        if (loseSubmissionResponse && sqlConnection is null)
            throw new InvalidOperationException("The interrupted submission test requires disposable SQL storage.");

        if (sqlConnection is not null)
        {
            ValidateSqlConnection(sqlConnection);
            _documentRoot = Directory.CreateTempSubdirectory("mortgage-browser-").FullName;
        }

        var tenant = Guid.NewGuid().ToString();
        var customer = Guid.NewGuid().ToString();
        var otherCustomer = Guid.NewGuid().ToString();
        var staff = Guid.NewGuid().ToString();
        var staffClient = Guid.NewGuid().ToString();
        var apiClient = Guid.NewGuid().ToString();
        var developmentKey = Guid.NewGuid().ToString("N") + Guid.NewGuid().ToString("N");
        var staffKey = Guid.NewGuid().ToString("N") + Guid.NewGuid().ToString("N");

        var eligibilityUrl = StartHost<eligibility::Program>(
            new() { ["EligibilityService:ApiKey"] = developmentKey });

        var apiUrl = StartHost<mortgageapi::Program>(new()
        {
            ["AzureAd:TenantId"] = tenant,
            ["AzureAd:ClientId"] = apiClient,
            ["MortgageApi:CustomerClientId"] = Guid.NewGuid().ToString(),
            ["MortgageApi:StaffClientId"] = staffClient,
            ["MortgageApi:DevelopmentKey"] = developmentKey,
            ["EligibilityService:BaseUrl"] = eligibilityUrl.AbsoluteUri,
            ["EligibilityService:ApiKey"] = developmentKey,
            ["Persistence:Provider"] = sqlConnection is null ? "InMemory" : "SqlServer",
            ["Persistence:RootPath"] = _documentRoot,
            ["Persistence:RunMigrationsOnStartup"] = "true",
            ["ConnectionStrings:mortgages"] = sqlConnection,
            ["DocumentStorage:Provider"] = "File",
            ["ProductService:UseMock"] = "true",
            ["PrototypeDemo:SeedMortgages"] = "false",
            ["Notifications:Enabled"] = "false"
        }, services =>
        {
            services.AddAuthentication().AddScheme<AuthenticationSchemeOptions, SimulatedStaffHandler>(
                SimulatedStaffHandler.SchemeName, _ => { });
            services.AddSingleton(new SimulatedStaffIdentity(staffKey, tenant, staff, staffClient));
            services.PostConfigure<PolicySchemeOptions>("MortgageAuthentication", options =>
            {
                var previous = options.ForwardDefaultSelector;
                options.ForwardDefaultSelector = context =>
                    context.Request.Headers.ContainsKey(SimulatedStaffHandler.Header)
                        ? SimulatedStaffHandler.SchemeName
                        : previous?.Invoke(context);
            });
        });
        _apiUrl = apiUrl;
        _developmentKey = developmentKey;
        _tenant = tenant;
        _otherCustomer = otherCustomer;

        CustomerUrl = StartHost<customerweb::Program>(new()
        {
            ["CustomerIdentity:Enabled"] = "true",
            ["CustomerIdentity:Instance"] = "https://example.invalid/",
            ["CustomerIdentity:TenantId"] = tenant,
            ["CustomerIdentity:ClientId"] = Guid.NewGuid().ToString(),
            ["CustomerIdentity:ClientSecret"] = "test-only",
            ["MortgageApi:BaseUrl"] = apiUrl.AbsoluteUri,
            ["MortgageApi:DevelopmentKey"] = developmentKey,
            ["Session:Provider"] = "Memory"
        }, services =>
        {
            ConfigureSignIn(services, tenant, customer, staff: false, otherCustomer: otherCustomer);
            if (loseSubmissionResponse)
                services.AddHttpClient(nameof(IMortgageApplicationService))
                    .AddHttpMessageHandler(() => new LoseSubmissionResponseHandler(_submissionResponseLoss));
        }, useHttps: true);

        StaffUrl = StartHost<staffweb::Program>(new()
        {
            ["AzureAd:TenantId"] = tenant,
            ["AzureAd:ClientId"] = staffClient,
            ["AzureAd:ClientSecret"] = "test-only",
            ["MortgageApi:BaseUrl"] = apiUrl.AbsoluteUri,
            ["MortgageApi:Scope"] = $"api://{apiClient}/Mortgage.Staff"
        }, services =>
        {
            ConfigureSignIn(services, tenant, staff, staff: true);
            services.RemoveAll<IMortgageApiCredentials>();
            services.AddScoped<IMortgageApiCredentials>(_ => new SimulatedStaffCredentials(staffKey));
        }, useHttps: true);
    }

    private static SqlConnectionStringBuilder ValidateSqlConnection(string sqlConnection)
    {
        var builder = new SqlConnectionStringBuilder(sqlConnection);
        if (!Regex.IsMatch(builder.DataSource, @"^127\.0\.0\.1,[0-9]{1,5}$") ||
            !Regex.IsMatch(builder.InitialCatalog, @"^mortgage_browser_test_[0-9a-f]{32}$") ||
            !string.IsNullOrEmpty(builder.AttachDBFilename) ||
            !string.IsNullOrEmpty(builder.FailoverPartner))
        {
            throw new InvalidOperationException("The SQL browser journey requires a uniquely named disposable database on IPv4 loopback.");
        }
        return builder;
    }

    private Uri StartHost<T>(
        Dictionary<string, string?> settings, Action<IServiceCollection>? configure = null, bool useHttps = false)
        where T : class
    {
        var factory = new SimulatedFactory<T>(settings, configure);
        _hosts.Add(factory);
        factory.UseKestrel(options => options.Listen(IPAddress.Loopback, 0, listen =>
        {
            if (useHttps)
                listen.UseHttps(_certificate);
        }));
        var previous = new Dictionary<string, string?>();
        try
        {
            settings["ApplicationInsights:ConnectionString"] = "";
            settings["OTEL_EXPORTER_OTLP_ENDPOINT"] = "";
            foreach (var (key, value) in settings)
            {
                var name = key.Replace(":", "__", StringComparison.Ordinal);
                previous[name] = Environment.GetEnvironmentVariable(name);
                Environment.SetEnvironmentVariable(name, value);
            }
            factory.StartServer();
        }
        finally
        {
            foreach (var (name, value) in previous)
                Environment.SetEnvironmentVariable(name, value);
        }
        var address = factory.Services.GetRequiredService<IServer>().Features
            .Get<IServerAddressesFeature>()?.Addresses.Single()
            ?? throw new InvalidOperationException("The simulated test host did not report an address.");
        var uri = new Uri(address);
        return new UriBuilder(uri) { Host = "localhost" }.Uri;
    }

    private static void ConfigureSignIn(
        IServiceCollection services, string tenant, string subject, bool staff, string? otherCustomer = null)
    {
        services.PostConfigure<OpenIdConnectOptions>(OpenIdConnectDefaults.AuthenticationScheme, options =>
        {
            var configuration = new OpenIdConnectConfiguration
            {
                Issuer = "https://example.invalid/",
                AuthorizationEndpoint = "https://example.invalid/authorize"
            };
            options.ConfigurationManager = new StaticConfigurationManager<OpenIdConnectConfiguration>(configuration);
            options.Events.OnRedirectToIdentityProvider = async context =>
            {
                var identity = otherCustomer is not null &&
                    context.HttpContext.Request.Headers[OtherCustomerHeader] == "true" ? otherCustomer : subject;
                var claims = new List<Claim>
                {
                    new("tid", tenant),
                    new("oid", identity),
                    new(ClaimTypes.Name, "Fictional test user")
                };
                if (staff)
                {
                    claims.Add(new Claim("http://schemas.microsoft.com/identity/claims/tenantid", tenant));
                    claims.Add(new Claim("http://schemas.microsoft.com/identity/claims/objectidentifier", subject));
                    claims.Add(new Claim(ClaimTypes.Role, "MortgageStaff"));
                }

                var principal = new ClaimsPrincipal(new ClaimsIdentity(claims, "SimulatedIdentity"));
                var properties = new AuthenticationProperties();
                // RemoteAuthenticationHandler checks which scheme issued its cookie.
                properties.Items[".AuthScheme"] = OpenIdConnectDefaults.AuthenticationScheme;
                await context.HttpContext.SignInAsync(CookieAuthenticationDefaults.AuthenticationScheme, principal, properties);
                context.HandleResponse();
                context.Response.Redirect(context.Properties.RedirectUri ?? "/");
            };
        });
    }

    public async Task VerifyStaffAuthorizationAsync()
    {
        using var client = new HttpClient { BaseAddress = _apiUrl };
        using var invalidStaff = new HttpRequestMessage(HttpMethod.Get, "api/v1/mortgages/staff");
        invalidStaff.Headers.Add(SimulatedStaffHandler.Header, "invalid");
        using var invalidResponse = await client.SendAsync(invalidStaff);
        Assert.Equal(HttpStatusCode.Unauthorized, invalidResponse.StatusCode);

        using var customer = new HttpRequestMessage(HttpMethod.Get, "api/v1/mortgages/staff");
        customer.Headers.Add("X-Development-Api-Key", _developmentKey);
        using var customerResponse = await client.SendAsync(customer);
        Assert.Equal(HttpStatusCode.Forbidden, customerResponse.StatusCode);
    }

    public async Task VerifyOtherCustomerCannotReadDocumentAsync(Guid applicationId, Guid documentId)
    {
        using var client = new HttpClient { BaseAddress = _apiUrl };
        client.DefaultRequestHeaders.Add("X-Development-Api-Key", _developmentKey);
        client.DefaultRequestHeaders.Add("X-Mortgage-Account", $"account:{_tenant}:{_otherCustomer}");
        Console.WriteLine("The following forbidden document request is expected.");
        using var response = await client.GetAsync(
            $"api/v1/mortgages/{applicationId:D}/documents/{documentId:D}", TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.Forbidden, response.StatusCode);
    }

    public void VerifySubmissionWasRetried()
    {
        var attempts = _submissionResponseLoss.Attempts.ToArray();
        Assert.Equal(1, _submissionResponseLoss.LostResponses);
        Assert.Equal(2, attempts.Length);
        Assert.Equal(attempts[0], attempts[1]);
    }

    public async ValueTask DisposeAsync()
    {
        try
        {
            for (var index = _hosts.Count - 1; index >= 0; index--)
                await _hosts[index].DisposeAsync();
        }
        finally
        {
            _certificate.Dispose();
            if (_documentRoot is not null && Directory.Exists(_documentRoot))
                Directory.Delete(_documentRoot, recursive: true);
        }
    }

    private static X509Certificate2 CreateCertificate()
    {
        using var key = RSA.Create(2048);
        var request = new CertificateRequest("CN=localhost", key, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
        var names = new SubjectAlternativeNameBuilder();
        names.AddDnsName("localhost");
        request.CertificateExtensions.Add(names.Build());
        return request.CreateSelfSigned(DateTimeOffset.UtcNow.AddMinutes(-1), DateTimeOffset.UtcNow.AddHours(1));
    }

    private sealed class SimulatedFactory<T>(
        Dictionary<string, string?> settings, Action<IServiceCollection>? configure) : WebApplicationFactory<T>
        where T : class
    {
        protected override void ConfigureWebHost(IWebHostBuilder builder)
        {
            builder.UseEnvironment("Development");
            builder.ConfigureAppConfiguration((_, configuration) => configuration.AddInMemoryCollection(settings));
            builder.ConfigureTestServices(services =>
            {
                services.AddDataProtection().UseEphemeralDataProtectionProvider();
                services.AddSingleton<ILoggerFactory>(_ =>
                    LoggerFactory.Create(logging => logging.AddSimpleConsole().SetMinimumLevel(LogLevel.Warning)));
                configure?.Invoke(services);
            });
        }
    }

    private sealed record SimulatedStaffIdentity(string Key, string Tenant, string Subject, string Client);

    private sealed class SubmissionResponseLoss
    {
        public ConcurrentQueue<(string Body, string Version)> Attempts { get; } = new();
        public int LostResponses;
    }

    private sealed class LoseSubmissionResponseHandler(SubmissionResponseLoss state) : DelegatingHandler
    {
        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            var isSubmission = request.Method == HttpMethod.Post &&
                request.RequestUri?.AbsolutePath.EndsWith("/customer-submission", StringComparison.Ordinal) == true;
            if (isSubmission)
            {
                var body = request.Content is not null
                    ? await request.Content.ReadAsStringAsync(cancellationToken)
                    : throw new InvalidOperationException("The customer submission has no request body.");
                var version = request.Headers.GetValues("X-Expected-Version").Single();
                state.Attempts.Enqueue((body, version));
            }

            var response = await base.SendAsync(request, cancellationToken);
            if (isSubmission && response.IsSuccessStatusCode && Interlocked.CompareExchange(ref state.LostResponses, 1, 0) == 0)
            {
                response.Dispose();
                throw new HttpRequestException("Simulated loss of the successful submission response.");
            }
            return response;
        }
    }

    private sealed class SimulatedStaffCredentials(string key) : IMortgageApiCredentials
    {
        public Task ApplyAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            cancellationToken.ThrowIfCancellationRequested();
            request.Headers.Add(SimulatedStaffHandler.Header, key);
            return Task.CompletedTask;
        }
    }

    private sealed class SimulatedStaffHandler(
        IOptionsMonitor<AuthenticationSchemeOptions> options, ILoggerFactory logger, UrlEncoder encoder,
        SimulatedStaffIdentity identity) : AuthenticationHandler<AuthenticationSchemeOptions>(options, logger, encoder)
    {
        public const string SchemeName = "SimulatedStaff";
        public const string Header = "X-E2E-Staff";

        protected override Task<AuthenticateResult> HandleAuthenticateAsync()
        {
            if (Request.Headers[Header] != identity.Key)
                return Task.FromResult(AuthenticateResult.Fail("Invalid simulated staff credential."));
            var claims = new[]
            {
                new Claim("tid", identity.Tenant),
                new Claim("oid", identity.Subject),
                new Claim("azp", identity.Client),
                new Claim("scp", "Mortgage.Staff"),
                new Claim("roles", "MortgageStaff")
            };
            var principal = new ClaimsPrincipal(new ClaimsIdentity(claims, SchemeName));
            return Task.FromResult(AuthenticateResult.Success(new AuthenticationTicket(principal, SchemeName)));
        }
    }
}
