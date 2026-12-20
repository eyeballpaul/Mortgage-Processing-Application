using System.Net;
using System.Text;
using System.Text.RegularExpressions;
using System.Text.Json;
using System.Security.Claims;
using System.Text.Encodings.Web;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Hosting.Server;
using Microsoft.AspNetCore.Hosting.Server.Features;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.DependencyInjection.Extensions;
using Microsoft.Extensions.Caching.Distributed;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;
using PD.Mortgages.Abstractions.Services;
using PD.Mortgages.Application.Services;
using PD.Mortgages.Abstractions.Models;
using PD.Mortgages.Client;
using PD.Mortgages.Domain.Types.Enums;
using PD.Mortgages.Customer.Web.Controllers;

namespace PD.Mortgages.Tests;

public sealed class CustomerApplicationStartTests
{
    private const string OperatorKey = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";
    private const string CustomerTenant = "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa";

    private static string Progress(string page) =>
        Regex.Match(page, "<nav class=\"wizard-progress\"[\\s\\S]*?</nav>").Value;

    private static string Stage(string progress, string label) =>
        Regex.Matches(Regex.Match(progress, "<ol class=\"stage-labels\"[\\s\\S]*?</ol>").Value,
                "<li\\b[^>]*>[\\s\\S]*?</li>").Select(match => match.Value)
            .Single(item => item.Contains(label, StringComparison.Ordinal));

    private static string Substep(string progress, string label) =>
        Regex.Matches(Regex.Match(progress, "<ol class=\"substeps\"[\\s\\S]*?</ol>").Value,
                "<li\\b[^>]*>[\\s\\S]*?</li>").Select(match => match.Value)
            .Single(item => item.Contains(label, StringComparison.Ordinal));

    private static void ConfigureCustomerAuthentication(IServiceCollection services)
    {
        services.AddAuthentication().AddScheme<AuthenticationSchemeOptions, CustomerTestAuthenticationHandler>("CustomerTest", _ => { });
        services.PostConfigure<AuthenticationOptions>(options =>
        {
            options.DefaultAuthenticateScheme = "CustomerTest";
            options.DefaultChallengeScheme = "CustomerTest";
        });
    }

    private sealed class CustomerTestAuthenticationHandler(
        IOptionsMonitor<AuthenticationSchemeOptions> options, ILoggerFactory logger, UrlEncoder encoder)
        : AuthenticationHandler<AuthenticationSchemeOptions>(options, logger, encoder)
    {
        protected override Task<AuthenticateResult> HandleAuthenticateAsync()
        {
            var claims = new List<Claim>
            {
                new("tid", CustomerTenant), new("oid", "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb")
            };
            if (Request.Headers.TryGetValue("X-Test-Raw-Name", out var rawName))
                claims.Add(new Claim("name", rawName.ToString()));
            if (Request.Headers.TryGetValue("X-Test-Mapped-Name", out var mappedName))
                claims.Add(new Claim(ClaimTypes.Name, mappedName.ToString()));
            var principal = new ClaimsPrincipal(new ClaimsIdentity(claims, Scheme.Name));
            return Task.FromResult(AuthenticateResult.Success(new AuthenticationTicket(principal, Scheme.Name)));
        }
    }

    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public async Task CustomerNavigationPlacesHelpBeforeSignInOrOut(bool signedIn)
    {
        using var factory = new WebApplicationFactory<WizardController>().WithWebHostBuilder(builder =>
        {
            builder.UseEnvironment("Development");
            if (signedIn)
                builder.ConfigureServices(ConfigureCustomerAuthentication);
        });
        using var client = factory.CreateClient();
        var page = await client.GetStringAsync("/", TestContext.Current.CancellationToken);
        var navigation = Regex.Match(page, "<nav\\b[^>]*\\bclass=\"header-nav\"[^>]*>[\\s\\S]*?</nav>").Value;
        Assert.NotEmpty(navigation);

        if (signedIn)
            Assert.Matches("Your applications[\\s\\S]*Help[\\s\\S]*Sign out", navigation);
        else
        {
            Assert.Matches("Help[\\s\\S]*Sign in / register", navigation);
            Assert.DoesNotContain("header-user", navigation);
        }
    }

    [Theory]
    [InlineData("Alex <Example>", null, "Signed in as Alex &lt;Example&gt;")]
    [InlineData(null, "Mapped Name", "Signed in as Mapped Name")]
    [InlineData(null, null, "Signed in")]
    public async Task CustomerNavigationShowsAvailableSignedInName(string? rawName, string? mappedName, string expected)
    {
        using var factory = new WebApplicationFactory<WizardController>().WithWebHostBuilder(builder =>
        {
            builder.UseEnvironment("Development");
            builder.ConfigureServices(ConfigureCustomerAuthentication);
        });
        using var client = factory.CreateClient();
        if (rawName is not null) client.DefaultRequestHeaders.Add("X-Test-Raw-Name", rawName);
        if (mappedName is not null) client.DefaultRequestHeaders.Add("X-Test-Mapped-Name", mappedName);
        var page = await client.GetStringAsync("/", TestContext.Current.CancellationToken);
        var userLabel = Regex.Match(page, "<span\\b[^>]*\\bclass=\"header-user\"[^>]*>([^<]*)</span>");
        Assert.Equal(expected, userLabel.Groups[1].Value);
    }

    [Theory]
    [InlineData(false)]
    [InlineData(true)]
    public async Task ChoosingMortgageExplainsSignInOnlyForAnonymousCustomers(bool signedIn)
    {
        var transport = new LostSubmissionHandler();
        using var factory = new WebApplicationFactory<WizardController>().WithWebHostBuilder(builder =>
        {
            builder.UseEnvironment("Development");
            builder.ConfigureAppConfiguration((_, configuration) =>
                configuration.AddInMemoryCollection(new Dictionary<string, string?>
                {
                    ["MortgageApi:DevelopmentKey"] = "test-development-key-01234567890123456789",
                    ["CustomerIdentity:TenantId"] = CustomerTenant
                }));
            builder.ConfigureServices(services =>
            {
                if (signedIn) ConfigureCustomerAuthentication(services);
                services.AddHttpClient<IMortgageApplicationService, MortgageApiClient>()
                    .ConfigurePrimaryHttpMessageHandler(() => transport);
            });
        });
        using var client = factory.CreateClient(new WebApplicationFactoryClientOptions { AllowAutoRedirect = false });
        var html = await client.GetStringAsync("/", TestContext.Current.CancellationToken);
        var token = Regex.Match(html, "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;
        using var start = await client.PostAsync("/application/start",
            new FormUrlEncodedContent([new("__RequestVerificationToken", token)]), TestContext.Current.CancellationToken);
        var estimate = await client.GetStringAsync("/application/qualification", TestContext.Current.CancellationToken);
        var estimateProgress = Progress(estimate);
        Assert.Contains("Get an estimate", estimateProgress);
        Assert.Contains("Choose a mortgage", estimateProgress);
        Assert.Contains("Sign in &amp; save", estimateProgress);
        Assert.Contains("Review &amp; submit", estimateProgress);
        Assert.Contains("class=\"active\" aria-current=\"step\"", Stage(estimateProgress, "Get an estimate"));
        Assert.DoesNotContain("class=\"complete\"", Stage(estimateProgress, "Choose a mortgage"));
        if (signedIn)
            Assert.Contains("class=\"complete\"", Stage(estimateProgress, "Sign in &amp; save"));
        else
            Assert.DoesNotContain("class=\"complete\"", Stage(estimateProgress, "Sign in &amp; save"));
        Assert.Contains("Your plans", estimateProgress);
        Assert.Contains("About you", estimateProgress);
        Assert.Contains("class=\"active\" aria-current=\"step\"", Substep(estimateProgress, "Your plans"));
        Assert.DoesNotContain("% complete", estimateProgress);
        Assert.Contains("you can upload supporting documents afterwards", estimate);

        var products = await client.GetStringAsync("/application/products", TestContext.Current.CancellationToken);
        var productProgress = Progress(products);
        Assert.Contains("class=\"active\" aria-current=\"step\"", Stage(productProgress, "Choose a mortgage"));
        Assert.Contains("class=\"active\" aria-current=\"step\"", Substep(productProgress, "Choose a mortgage"));
        Assert.Contains("class=\"complete\"", Stage(productProgress, "Get an estimate"));
        Assert.Contains(signedIn ? "Review your application" : "Sign in or create an account", productProgress);
        Assert.Contains("After submission: you can upload supporting documents.", productProgress);
        using var selection = await client.PostAsync("/application/products", new FormUrlEncodedContent([
            new("__RequestVerificationToken", token), new("expectedVersion", "7"), new("SelectedProductId", "fixed-2")
        ]), TestContext.Current.CancellationToken);
        Assert.Equal("/application/review", selection.Headers.Location?.OriginalString);

        using var response = await client.GetAsync("/application/review", TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var page = await response.Content.ReadAsStringAsync(TestContext.Current.CancellationToken);
        var reviewProgress = Progress(page);
        if (signedIn)
        {
            Assert.Contains("class=\"active\" aria-current=\"step\"", Stage(reviewProgress, "Review &amp; submit"));
            Assert.Contains("class=\"active\" aria-current=\"step\"", Substep(reviewProgress, "Review your application"));
            Assert.DoesNotContain("class=\"complete\"", Substep(reviewProgress, "Submit your application"));
            Assert.Contains("class=\"complete\"", Stage(reviewProgress, "Sign in &amp; save"));
            Assert.Contains("Review your application", page);
            Assert.DoesNotContain("Your mortgage choice is ready", page);
            Assert.Contains("Submit your application", reviewProgress);

            transport.ApplicationStatus = 1;
            var documents = await client.GetStringAsync("/application/documents", TestContext.Current.CancellationToken);
            var documentProgress = Progress(documents);
            Assert.Contains("class=\"complete\"", Stage(documentProgress, "Review &amp; submit"));
            Assert.Contains("Current:</strong> Supporting documents", documentProgress);
            Assert.DoesNotContain("aria-current=\"step\"", documentProgress);
            Assert.DoesNotContain("class=\"substeps\"", documentProgress);
            Assert.DoesNotContain("% complete", documentProgress);
        }
        else
        {
            Assert.Contains("class=\"active\" aria-current=\"step\"", Stage(reviewProgress, "Sign in &amp; save"));
            Assert.Contains("class=\"active\" aria-current=\"step\"", Substep(reviewProgress, "Sign in or create an account"));
            Assert.DoesNotContain("class=\"complete\"", Substep(reviewProgress, "Save your application"));
            Assert.DoesNotContain("class=\"complete\"", Stage(reviewProgress, "Review &amp; submit"));
            Assert.Contains("Your mortgage choice is ready", page);
            Assert.Contains("You are not submitting your application yet", page);
            Assert.Contains("/account/login-and-save", page);
            Assert.Contains("name=\"returnUrl\" value=\"/application/review\"", page);
            Assert.Contains("Back to mortgages", page);
            Assert.Contains("Review your application", reviewProgress);
            Assert.Equal(0, transport.SubmissionAttempts);
        }
    }

    [Fact]
    public async Task EstimateSubstepsReflectSavedDataWhenReturningAndOnValidationError()
    {
        var transport = new LostSubmissionHandler { EmptyDraft = true };
        using var factory = new WebApplicationFactory<WizardController>().WithWebHostBuilder(builder =>
        {
            builder.UseEnvironment("Development");
            builder.ConfigureAppConfiguration((_, configuration) =>
                configuration.AddInMemoryCollection(new Dictionary<string, string?>
                {
                    ["MortgageApi:DevelopmentKey"] = "test-development-key-01234567890123456789"
                }));
            builder.ConfigureServices(services =>
                services.AddHttpClient<IMortgageApplicationService, MortgageApiClient>()
                    .ConfigurePrimaryHttpMessageHandler(() => transport));
        });
        using var client = factory.CreateClient(new WebApplicationFactoryClientOptions { AllowAutoRedirect = false });
        var home = await client.GetStringAsync("/", TestContext.Current.CancellationToken);
        var token = Regex.Match(home, "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;
        using var start = await client.PostAsync("/application/start",
            new FormUrlEncodedContent([new("__RequestVerificationToken", token)]), TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.Redirect, start.StatusCode);

        var progress = Progress(await client.GetStringAsync("/application/qualification", TestContext.Current.CancellationToken));
        Assert.DoesNotContain("class=\"complete\"", Substep(progress, "About you"));
        Assert.DoesNotContain("class=\"complete\"", Substep(progress, "Your finances"));
        Assert.DoesNotContain("class=\"complete\"", Substep(progress, "Decision in Principle"));

        transport.EmptyDraft = false;
        progress = Progress(await client.GetStringAsync("/application/finances", TestContext.Current.CancellationToken));
        Assert.Contains("class=\"complete\"", Substep(progress, "Your plans"));
        Assert.Contains("class=\"complete\"", Substep(progress, "About you"));
        Assert.Contains("class=\"active\" aria-current=\"step\"", Substep(progress, "Your finances"));
        Assert.Contains("class=\"complete\"", Substep(progress, "Credit check"));
        Assert.Contains("class=\"complete\"", Substep(progress, "Decision in Principle"));

        transport.MissingCommitments = true;
        var connections = await client.GetStringAsync("/application/connections", TestContext.Current.CancellationToken);
        Assert.DoesNotContain("class=\"complete\"", Substep(Progress(connections), "Your finances"));
        transport.MissingCommitments = false;
        transport.DecisionAvailable = false;
        progress = Progress(await client.GetStringAsync("/application/finances", TestContext.Current.CancellationToken));
        Assert.DoesNotContain("class=\"complete\"", Substep(progress, "Decision in Principle"));
        using var invalid = await client.PostAsync("/application/finances", new FormUrlEncodedContent([
            new("__RequestVerificationToken", token), new("expectedVersion", "7"),
            new("AnnualIncome", "1"), new("MonthlyCommitments", "0"), new("EmploymentType", "0")
        ]), TestContext.Current.CancellationToken);
        var invalidPage = await invalid.Content.ReadAsStringAsync(TestContext.Current.CancellationToken);
        Assert.Contains("Enter an annual income", invalidPage);
        progress = Progress(invalidPage);
        Assert.Contains("class=\"complete\"", Substep(progress, "Your plans"));
        Assert.Contains("class=\"active\" aria-current=\"step\"", Substep(progress, "Your finances"));
        Assert.DoesNotContain("class=\"complete\"", Substep(progress, "Decision in Principle"));
    }

    private sealed class MappedCustomerTestAuthenticationHandler(
        IOptionsMonitor<AuthenticationSchemeOptions> options, ILoggerFactory logger, UrlEncoder encoder)
        : AuthenticationHandler<AuthenticationSchemeOptions>(options, logger, encoder)
    {
        protected override Task<AuthenticateResult> HandleAuthenticateAsync()
        {
            if (!Request.Headers.ContainsKey("X-Test-Sign-In"))
                return Task.FromResult(AuthenticateResult.NoResult());

            var tenant = Request.Headers["X-Test-Sign-In"] == "wrong-tenant"
                ? "cccccccc-cccc-cccc-cccc-cccccccccccc"
                : CustomerTenant;
            var principal = new ClaimsPrincipal(new ClaimsIdentity(
                [
                    new Claim("http://schemas.microsoft.com/identity/claims/tenantid", tenant),
                    new Claim("http://schemas.microsoft.com/identity/claims/objectidentifier", "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb")
                ], Scheme.Name));
            return Task.FromResult(AuthenticateResult.Success(new AuthenticationTicket(principal, Scheme.Name)));
        }
    }

    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public async Task MappedIdentityClaimsMustMatchCustomerTenantToLinkDraft(bool validTenant)
    {
        var transport = new LinkDraftHandler();
        using var factory = new WebApplicationFactory<WizardController>().WithWebHostBuilder(builder =>
        {
            builder.UseEnvironment("Development");
            builder.ConfigureAppConfiguration((_, configuration) =>
                configuration.AddInMemoryCollection(new Dictionary<string, string?>
                {
                    ["MortgageApi:DevelopmentKey"] = "test-development-key-01234567890123456789",
                    ["CustomerIdentity:TenantId"] = CustomerTenant
                }));
            builder.ConfigureServices(services =>
            {
                services.AddAuthentication().AddScheme<AuthenticationSchemeOptions, MappedCustomerTestAuthenticationHandler>("MappedCustomerTest", _ => { });
                services.PostConfigure<AuthenticationOptions>(options =>
                {
                    options.DefaultAuthenticateScheme = "MappedCustomerTest";
                    options.DefaultChallengeScheme = "MappedCustomerTest";
                });
                services.AddHttpClient<IMortgageApplicationService, MortgageApiClient>()
                    .ConfigurePrimaryHttpMessageHandler(() => transport);
                services.AddHttpClient<ICustomerAccountService, MortgageApiClient>()
                    .ConfigurePrimaryHttpMessageHandler(() => transport);
            });
        });
        using var client = factory.CreateClient(new WebApplicationFactoryClientOptions { AllowAutoRedirect = false });
        var home = await client.GetStringAsync("/", TestContext.Current.CancellationToken);
        var token = Regex.Match(home, "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;
        using var start = await client.PostAsync("/application/start", new FormUrlEncodedContent([new("__RequestVerificationToken", token)]), TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.Redirect, start.StatusCode);

        client.DefaultRequestHeaders.Add("X-Test-Sign-In", validTenant ? "true" : "wrong-tenant");
        var link = await client.GetStringAsync("/account/link?returnUrl=%2Fapplication%2Freview", TestContext.Current.CancellationToken);
        token = Regex.Match(link, "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;
        using var response = await client.PostAsync("/account/link", new FormUrlEncodedContent([
            new("__RequestVerificationToken", token), new("returnUrl", "/application/review")]), TestContext.Current.CancellationToken);

        if (validTenant)
        {
            Assert.Equal(HttpStatusCode.Redirect, response.StatusCode);
            Assert.Equal("/application/review", response.Headers.Location?.OriginalString);
            Assert.Equal($"account:{CustomerTenant}:bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb", transport.Account);
            Assert.Equal(transport.Id, transport.LinkedId);
        }
        else
        {
            Assert.Equal(HttpStatusCode.Forbidden, response.StatusCode);
            Assert.Contains("could not confirm", await response.Content.ReadAsStringAsync(TestContext.Current.CancellationToken));
            Assert.Null(transport.Account);
            Assert.Null(transport.LinkedId);
        }
    }

    private sealed class LinkDraftHandler : HttpMessageHandler
    {
        public Guid Id { get; } = Guid.NewGuid();
        public Guid? LinkedId { get; private set; }
        public string? Account { get; private set; }

        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            if (request.RequestUri!.AbsolutePath.EndsWith("/transfer", StringComparison.Ordinal))
            {
                Account = request.Headers.GetValues("X-Mortgage-Account").Single();
                LinkedId = Guid.Parse(request.RequestUri.Segments[^2].TrimEnd('/'));
                return Task.FromResult(new HttpResponseMessage(HttpStatusCode.NoContent));
            }
            return Task.FromResult(new HttpResponseMessage(HttpStatusCode.Created)
            {
                Content = new StringContent($"{{\"id\":\"{Id}\",\"documents\":[]}}", Encoding.UTF8, "application/json")
            });
        }
    }

    private sealed class TestOpenIdConnectHandler(
        IOptionsMonitor<AuthenticationSchemeOptions> options, ILoggerFactory logger, UrlEncoder encoder)
        : AuthenticationHandler<AuthenticationSchemeOptions>(options, logger, encoder)
    {
        protected override Task<AuthenticateResult> HandleAuthenticateAsync() =>
            Task.FromResult(AuthenticateResult.NoResult());

        protected override Task HandleChallengeAsync(AuthenticationProperties properties)
        {
            Response.Redirect(properties.RedirectUri!);
            return Task.CompletedTask;
        }
    }

    [Fact]
    public async Task SignInAutomaticallyContinuesSavingAndAllowsRetryAfterFailure()
    {
        var transport = new LostSubmissionHandler();
        var accounts = new TestAccounts { FailNextTransfer = true };
        using var factory = new WebApplicationFactory<WizardController>().WithWebHostBuilder(builder =>
        {
            builder.UseEnvironment("Development");
            builder.ConfigureAppConfiguration((_, configuration) =>
                configuration.AddInMemoryCollection(new Dictionary<string, string?>
                {
                    ["MortgageApi:DevelopmentKey"] = "test-development-key-01234567890123456789",
                    ["CustomerIdentity:Enabled"] = "true",
                    ["CustomerIdentity:TenantId"] = CustomerTenant,
                    ["CustomerIdentity:ClientId"] = "dddddddd-dddd-dddd-dddd-dddddddddddd",
                    ["CustomerIdentity:ClientSecret"] = "test-client-secret",
                    ["CustomerIdentity:Instance"] = "https://example.ciamlogin.com/"
                }));
            builder.ConfigureServices(services =>
            {
                services.AddAuthentication()
                    .AddScheme<AuthenticationSchemeOptions, MappedCustomerTestAuthenticationHandler>("MappedCustomerTest", _ => { })
                    .AddScheme<AuthenticationSchemeOptions, TestOpenIdConnectHandler>("OpenIdConnect", _ => { });
                services.PostConfigure<AuthenticationOptions>(options =>
                {
                    options.DefaultAuthenticateScheme = "MappedCustomerTest";
                    options.DefaultChallengeScheme = "MappedCustomerTest";
                });
                services.AddHttpClient<IMortgageApplicationService, MortgageApiClient>()
                    .ConfigurePrimaryHttpMessageHandler(() => transport);
                services.AddSingleton<ICustomerAccountService>(accounts);
            });
        });
        using var client = factory.CreateClient(new WebApplicationFactoryClientOptions { AllowAutoRedirect = false });
        var home = await client.GetStringAsync("/", TestContext.Current.CancellationToken);
        var token = Regex.Match(home, "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;
        using var start = await client.PostAsync("/application/start",
            new FormUrlEncodedContent([new("__RequestVerificationToken", token)]), TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.Redirect, start.StatusCode);
        using var noToken = await client.PostAsync("/account/login-and-save", null, TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.BadRequest, noToken.StatusCode);

        using var signIn = await client.PostAsync("/account/login-and-save", new FormUrlEncodedContent([
            new("__RequestVerificationToken", token), new("returnUrl", "/application/review")]), TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.Redirect, signIn.StatusCode);
        var continuation = signIn.Headers.Location!.OriginalString;
        Assert.StartsWith("/account/link?", continuation);
        Assert.Contains("linkToken=", continuation);
        Assert.Empty(accounts.Linked);

        client.DefaultRequestHeaders.Add("X-Test-Sign-In", "true");
        var unrequested = await client.GetStringAsync("/account/link?linkToken=aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa",
            TestContext.Current.CancellationToken);
        Assert.Contains("data-automatic=\"false\"", unrequested);
        var page = await client.GetStringAsync(continuation, TestContext.Current.CancellationToken);
        Assert.Contains("data-automatic=\"true\"", page);
        Assert.Contains("/js/save-account.js", page);
        var savingProgress = Progress(page);
        Assert.Contains("class=\"active\" aria-current=\"step\"", Stage(savingProgress, "Sign in &amp; save"));
        Assert.Contains("class=\"complete\"", Substep(savingProgress, "Sign in or create an account"));
        Assert.Contains("class=\"active\" aria-current=\"step\"", Substep(savingProgress, "Save your application"));
        Assert.DoesNotContain("class=\"complete\"", Stage(savingProgress, "Get an estimate"));
        Assert.DoesNotContain("class=\"complete\"", Stage(savingProgress, "Choose a mortgage"));
        Assert.Contains("Continue your application", savingProgress);
        Assert.Empty(accounts.Linked);
        token = Regex.Match(page, "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;

        using var failure = await client.PostAsync("/account/link", new FormUrlEncodedContent([
            new("__RequestVerificationToken", token), new("returnUrl", "/application/review")]), TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.ServiceUnavailable, failure.StatusCode);
        var retryPage = await failure.Content.ReadAsStringAsync(TestContext.Current.CancellationToken);
        Assert.Contains("Try saving again", retryPage);
        Assert.Contains("Do not sign out", retryPage);
        Assert.Contains("class=\"active\" aria-current=\"step\"", Stage(Progress(retryPage), "Sign in &amp; save"));
        Assert.DoesNotContain("/js/save-account.js", retryPage);
        Assert.Empty(accounts.Linked);
        Assert.Contains("data-automatic=\"false\"", await client.GetStringAsync(continuation, TestContext.Current.CancellationToken));

        token = Regex.Match(retryPage, "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;
        using var retry = await client.PostAsync("/account/link", new FormUrlEncodedContent([
            new("__RequestVerificationToken", token), new("returnUrl", "/application/review")]), TestContext.Current.CancellationToken);
        Assert.Equal("/application/review", retry.Headers.Location?.OriginalString);
        Assert.Equal(transport.Id, Assert.Single(accounts.Linked));
        Assert.Equal(0, transport.SubmissionAttempts);
        var savedReview = await client.GetStringAsync("/application/review", TestContext.Current.CancellationToken);
        Assert.Contains("Your application has been saved to your account. It has not been submitted.", savedReview);
        Assert.Contains("class=\"complete\"", Stage(Progress(savedReview), "Sign in &amp; save"));
    }

    [Fact]
    public async Task LinkingRequiresConfirmationAndDoesNotSubmit()
    {
        var transport = new LostSubmissionHandler();
        var accounts = new TestAccounts();
        using var factory = new WebApplicationFactory<WizardController>().WithWebHostBuilder(builder =>
        {
            builder.UseEnvironment("Development");
            builder.ConfigureAppConfiguration((_, configuration) =>
                configuration.AddInMemoryCollection(new Dictionary<string, string?>
                {
                    ["MortgageApi:DevelopmentKey"] = "test-development-key-01234567890123456789",
                    ["CustomerIdentity:TenantId"] = CustomerTenant
                }));
            builder.ConfigureServices(services =>
            {
                ConfigureCustomerAuthentication(services);
                services.AddHttpClient<IMortgageApplicationService, MortgageApiClient>()
                    .ConfigurePrimaryHttpMessageHandler(() => transport);
                services.AddSingleton<ICustomerAccountService>(accounts);
            });
        });
        using var client = factory.CreateClient(new WebApplicationFactoryClientOptions { AllowAutoRedirect = false });
        var home = await client.GetStringAsync("/", TestContext.Current.CancellationToken);
        var token = Regex.Match(home, "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;
        await client.PostAsync("/application/start", new FormUrlEncodedContent([new("__RequestVerificationToken", token)]), TestContext.Current.CancellationToken);

        var link = await client.GetStringAsync("/account/link?returnUrl=%2Fapplication%2Freview", TestContext.Current.CancellationToken);
        Assert.Contains("does not submit", link);
        Assert.Empty(accounts.Linked);
        Assert.Equal(HttpStatusCode.BadRequest, (await client.PostAsync("/account/link", null, TestContext.Current.CancellationToken)).StatusCode);
        token = Regex.Match(link, "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;
        using var response = await client.PostAsync("/account/link", new FormUrlEncodedContent([
            new("__RequestVerificationToken", token), new("returnUrl", "/application/review")]), TestContext.Current.CancellationToken);
        Assert.Equal("/application/review", response.Headers.Location?.OriginalString);
        Assert.Equal(transport.Id, Assert.Single(accounts.Linked));
        Assert.Equal(0, transport.SubmissionAttempts);

        using var logout = await client.PostAsync("/account/logout", new FormUrlEncodedContent([
            new("__RequestVerificationToken", token)]), TestContext.Current.CancellationToken);
        Assert.Contains("signing out will lose it", await logout.Content.ReadAsStringAsync(TestContext.Current.CancellationToken));
    }

    private sealed class TestAccounts : ICustomerAccountService
    {
        public List<Guid> Linked { get; } = [];
        public IReadOnlyList<MortgageApplicationDto> Applications { get; init; } = [];
        public bool FailNextTransfer { get; set; }
        public Task TransferAsync(Guid applicationId, CancellationToken cancellationToken = default)
        {
            if (FailNextTransfer)
            {
                FailNextTransfer = false;
                throw new HttpRequestException("Temporary failure");
            }
            Linked.Add(applicationId);
            return Task.CompletedTask;
        }
        public Task<IReadOnlyList<MortgageApplicationDto>> ListAsync(CancellationToken cancellationToken = default) =>
            Task.FromResult(Applications);
    }

    [Fact]
    public async Task AccountShowsNextActionForDraftsAndSubmittedApplications()
    {
        static MortgageApplicationDto Application(ApplicationStatus status) => new(
            Guid.NewGuid(), DateTime.UtcNow, DateTime.UtcNow, status,
            null, null, null, null, null, null, null, null, null,
            false, false, null, null, [], null, 0);
        var accounts = new TestAccounts
        {
            Applications = [Application(ApplicationStatus.InProgress), Application(ApplicationStatus.Submitted)]
        };
        using var factory = new WebApplicationFactory<WizardController>().WithWebHostBuilder(builder =>
        {
            builder.UseEnvironment("Development");
            builder.ConfigureServices(services =>
            {
                ConfigureCustomerAuthentication(services);
                services.AddSingleton<ICustomerAccountService>(accounts);
            });
        });
        using var client = factory.CreateClient();

        var page = await client.GetStringAsync("/account/applications", TestContext.Current.CancellationToken);

        Assert.Contains("Next: continue your saved application.", page);
        Assert.Contains("Next: open the document checklist. 0 document(s) uploaded.", page);
    }

    [Fact]
    public async Task SignedInCustomerDoesNotLoseUnlinkedDraftOnHomeOrWizardNavigation()
    {
        var transport = new CreateApplicationHandler();
        using var factory = new WebApplicationFactory<WizardController>().WithWebHostBuilder(builder =>
        {
            builder.UseEnvironment("Development");
            builder.ConfigureAppConfiguration((_, configuration) =>
                configuration.AddInMemoryCollection(new Dictionary<string, string?>
                {
                    ["MortgageApi:DevelopmentKey"] = "test-development-key-01234567890123456789",
                    ["CustomerIdentity:TenantId"] = CustomerTenant
                }));
            builder.ConfigureServices(services =>
            {
                ConfigureCustomerAuthentication(services);
                services.AddHttpClient<IMortgageApplicationService, MortgageApiClient>()
                    .ConfigurePrimaryHttpMessageHandler(() => transport);
            });
        });
        using var client = factory.CreateClient(new WebApplicationFactoryClientOptions { AllowAutoRedirect = false });
        var home = await client.GetStringAsync("/", TestContext.Current.CancellationToken);
        var token = Regex.Match(home, "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;
        await client.PostAsync("/application/start", new FormUrlEncodedContent([new("__RequestVerificationToken", token)]), TestContext.Current.CancellationToken);
        transport.ReadStatus = HttpStatusCode.Forbidden;

        using var wizard = await client.GetAsync("/application/qualification", TestContext.Current.CancellationToken);
        Assert.Equal("/", wizard.Headers.Location?.OriginalString);
        using var response = await client.GetAsync("/", TestContext.Current.CancellationToken);
        Assert.StartsWith("/account/link", response.Headers.Location?.OriginalString);
        Assert.Contains("does not submit", await client.GetStringAsync("/account/link", TestContext.Current.CancellationToken));
    }

    private static HttpClient CreateSessionTestClient(WebApplicationFactory<WizardController> factory, bool useKestrel)
    {
        if (useKestrel)
        {
            factory.UseKestrel(options => options.Listen(IPAddress.Loopback, 0));
            factory.StartServer();
            var addresses = factory.Services.GetRequiredService<IServer>().Features.Get<IServerAddressesFeature>()!.Addresses;
            return new HttpClient(new HttpClientHandler { AllowAutoRedirect = false })
            {
                BaseAddress = new Uri(Assert.Single(addresses))
            };
        }
        factory.ClientOptions.AllowAutoRedirect = false;
        return factory.CreateClient();
    }

    [Theory]
    [InlineData(false)]
    [InlineData(true)]
    public async Task CreditCheckChoiceIsTheOnlyConsentSent(bool consent)
    {
        var transport = new LostSubmissionHandler();
        using var factory = new WebApplicationFactory<WizardController>().WithWebHostBuilder(builder =>
        {
            builder.UseEnvironment("Development");
            builder.ConfigureAppConfiguration((_, configuration) =>
                configuration.AddInMemoryCollection(new Dictionary<string, string?>
                {
                    ["MortgageApi:DevelopmentKey"] = "test-development-key-01234567890123456789"
                }));
            builder.ConfigureServices(services =>
                services.AddHttpClient<IMortgageApplicationService, MortgageApiClient>()
                    .ConfigurePrimaryHttpMessageHandler(() => transport));
        });
        using var client = factory.CreateClient(new WebApplicationFactoryClientOptions { AllowAutoRedirect = false });
        var token = Regex.Match(await client.GetStringAsync("/", TestContext.Current.CancellationToken), "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;
        using var start = await client.PostAsync("/application/start", new FormUrlEncodedContent([new("__RequestVerificationToken", token)]), TestContext.Current.CancellationToken);
        var page = await client.GetStringAsync("/application/connections", TestContext.Current.CancellationToken);
        Assert.Contains("I agree to a credit check", page);
        Assert.Single(Regex.Matches(page, "type=\"checkbox\"").Cast<Match>());
        token = Regex.Match(page, "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;
        using var response = await client.PostAsync("/application/connections", new FormUrlEncodedContent([
                new("__RequestVerificationToken", token),
                new("expectedVersion", "7"),
                new("CreditCheckConsent", consent.ToString())
            ]), TestContext.Current.CancellationToken);

        Assert.Equal("/application/decision-in-principle", response.Headers.Location?.OriginalString);
        using var body = JsonDocument.Parse(Assert.IsType<string>(transport.ConsentRequest));
        var property = Assert.Single(body.RootElement.EnumerateObject());
        Assert.Equal("creditCheckConsent", property.Name);
        Assert.Equal(consent, property.Value.GetBoolean());
    }

    [Fact]
    public async Task ResponseCorrelationUsesIncomingW3CTraceId()
    {
        using var factory = new WebApplicationFactory<WizardController>().WithWebHostBuilder(builder =>
            builder.UseEnvironment("Development"));
        using var client = factory.CreateClient();
        using var request = new HttpRequestMessage(HttpMethod.Get, "/?sensitive=fake-test-secret");
        request.Headers.Add("traceparent", "00-0123456789abcdef0123456789abcdef-0123456789abcdef-01");
        using var response = await client.SendAsync(request, TestContext.Current.CancellationToken);
        Assert.Equal("0123456789abcdef0123456789abcdef", response.Headers.GetValues("X-Correlation-ID").Single());
    }

    [Fact]
    public async Task DeepCheckDetectsUnavailableSessionStoreWithoutFailingReadiness()
    {
        var cache = new UnavailableCache();
        using var factory = new WebApplicationFactory<WizardController>().WithWebHostBuilder(builder =>
        {
            builder.UseEnvironment("Development");
            builder.ConfigureAppConfiguration((_, configuration) =>
                configuration.AddInMemoryCollection(new Dictionary<string, string?>
                {
                    ["HealthChecks:OperatorKey"] = OperatorKey
                }));
            builder.ConfigureServices(services =>
            {
                services.RemoveAll<IDistributedCache>();
                services.AddSingleton<IDistributedCache>(cache);
                services.AddHttpClient("MortgageApiHealth").ConfigurePrimaryHttpMessageHandler(() => new HealthyApiHandler());
            });
        });
        using var client = factory.CreateClient();
        client.DefaultRequestHeaders.Add("X-Operator-Key", OperatorKey);
        Assert.Equal(HttpStatusCode.OK, (await client.GetAsync("/health/live", TestContext.Current.CancellationToken)).StatusCode);
        Assert.Equal(HttpStatusCode.OK, (await client.GetAsync("/health/ready", TestContext.Current.CancellationToken)).StatusCode);
        Assert.Equal(0, cache.CallCount);
        Assert.Equal(HttpStatusCode.ServiceUnavailable, (await client.GetAsync("/health/deep", TestContext.Current.CancellationToken)).StatusCode);
        Assert.True(cache.CallCount > 0);
    }

    [Theory]
    [InlineData("/health/deep")]
    [InlineData("/health/deep/")]
    [InlineData("/health/dependencies")]
    [InlineData("/health/dependencies/")]
    public async Task CustomerDependencyChecksRequireOperatorKey(string path)
    {
        var cache = new UnavailableCache();
        using var factory = new WebApplicationFactory<WizardController>().WithWebHostBuilder(builder =>
        {
            builder.UseEnvironment("Development");
            builder.ConfigureAppConfiguration((_, configuration) =>
                configuration.AddInMemoryCollection(new Dictionary<string, string?>
                {
                    ["HealthChecks:OperatorKey"] = OperatorKey
                }));
            builder.ConfigureServices(services =>
            {
                services.RemoveAll<IDistributedCache>();
                services.AddSingleton<IDistributedCache>(cache);
            });
        });
        using var client = factory.CreateClient();
        using var missing = await client.GetAsync(path, TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.Forbidden, missing.StatusCode);
        using var request = new HttpRequestMessage(HttpMethod.Get, path);
        request.Headers.Add("X-Operator-Key", new string('a', 64));
        using var invalid = await client.SendAsync(request, TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.Forbidden, invalid.StatusCode);
        using var duplicate = new HttpRequestMessage(HttpMethod.Get, path);
        duplicate.Headers.Add("X-Operator-Key", [OperatorKey, OperatorKey]);
        using var ambiguous = await client.SendAsync(duplicate, TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.Forbidden, ambiguous.StatusCode);
        Assert.Equal(0, cache.CallCount);
    }

    [Fact]
    public void InvalidOperatorKeyFailsStartup()
    {
        using var factory = new WebApplicationFactory<WizardController>().WithWebHostBuilder(builder =>
        {
            builder.UseEnvironment("Development");
            builder.ConfigureAppConfiguration((_, configuration) =>
                configuration.AddInMemoryCollection(new Dictionary<string, string?>
                {
                    ["HealthChecks:OperatorKey"] = "too-short"
                }));
        });
        Assert.Throws<InvalidOperationException>(() => factory.CreateClient());
    }

    [Fact]
    public async Task CustomerDependencyChecksFailClosedWithoutConfiguredKey()
    {
        using var factory = new WebApplicationFactory<WizardController>().WithWebHostBuilder(builder =>
            builder.UseEnvironment("Development"));
        using var client = factory.CreateClient();
        using var response = await client.GetAsync("/health/deep", TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.ServiceUnavailable, response.StatusCode);
        Assert.Contains("not configured", await response.Content.ReadAsStringAsync(TestContext.Current.CancellationToken));
        Assert.Equal(HttpStatusCode.OK, (await client.GetAsync("/health/ready", TestContext.Current.CancellationToken)).StatusCode);
    }

    [Fact]
    public async Task ReplicaRequestLimitDoesNotBlockPlatformProbes()
    {
        using var factory = new WebApplicationFactory<WizardController>().WithWebHostBuilder(builder =>
            builder.UseEnvironment("Development"));
        using var client = factory.CreateClient();
        for (var i = 0; i < 300; i++)
        {
            using var response = await client.GetAsync("/not-a-route", TestContext.Current.CancellationToken);
            Assert.NotEqual(HttpStatusCode.TooManyRequests, response.StatusCode);
        }
        using var rejected = await client.GetAsync("/not-a-route", TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.TooManyRequests, rejected.StatusCode);
        Assert.Equal(HttpStatusCode.OK, (await client.GetAsync("/health/live", TestContext.Current.CancellationToken)).StatusCode);
        Assert.Equal(HttpStatusCode.OK, (await client.GetAsync("/health/ready", TestContext.Current.CancellationToken)).StatusCode);
    }

    [Fact]
    public async Task SessionReadFailureShowsTemporaryUnavailable()
    {
        using var factory = new WebApplicationFactory<WizardController>().WithWebHostBuilder(builder =>
        {
            builder.UseEnvironment("Development");
            builder.ConfigureServices(services =>
            {
                services.RemoveAll<IDistributedCache>();
                services.AddSingleton<IDistributedCache, UnavailableCache>();
            });
        });
        using var client = factory.CreateClient();
        using var response = await client.GetAsync("/", TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.ServiceUnavailable, response.StatusCode);
        Assert.Contains("temporarily unavailable", await response.Content.ReadAsStringAsync(TestContext.Current.CancellationToken), StringComparison.OrdinalIgnoreCase);
    }

    [Theory]
    [InlineData(false)]
    [InlineData(true)]
    public async Task SessionWriteFailureDoesNotReturnSuccessfulStart(bool useKestrel)
    {
        var transport = new LostSubmissionHandler();
        using var factory = new WebApplicationFactory<WizardController>().WithWebHostBuilder(builder =>
        {
            builder.UseEnvironment("Development");
            builder.ConfigureAppConfiguration((_, configuration) =>
                configuration.AddInMemoryCollection(new Dictionary<string, string?>
                {
                    ["MortgageApi:DevelopmentKey"] = "test-development-key-01234567890123456789"
                }));
            builder.ConfigureServices(services =>
            {
                services.RemoveAll<IDistributedCache>();
                services.AddSingleton<IDistributedCache, WriteFailingCache>();
                services.AddHttpClient<IMortgageApplicationService, MortgageApiClient>()
                    .ConfigurePrimaryHttpMessageHandler(() => transport);
            });
        });
        using var client = CreateSessionTestClient(factory, useKestrel);
        var page = await client.GetStringAsync("/", TestContext.Current.CancellationToken);
        var token = Regex.Match(page, "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;
        using var response = await client.PostAsync("/application/start",
            new FormUrlEncodedContent([new("__RequestVerificationToken", token)]), TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.ServiceUnavailable, response.StatusCode);
        Assert.Contains("temporarily unavailable", await response.Content.ReadAsStringAsync(TestContext.Current.CancellationToken), StringComparison.OrdinalIgnoreCase);
    }

    [Theory]
    [InlineData(false)]
    [InlineData(true)]
    public async Task LostSubmissionResponseCanBeRecoveredWithoutBrowsing(bool returnHome)
    {
        var transport = new LostSubmissionHandler();
        using var factory = new WebApplicationFactory<WizardController>().WithWebHostBuilder(builder =>
        {
            builder.UseEnvironment("Development");
            builder.ConfigureAppConfiguration((_, configuration) =>
                configuration.AddInMemoryCollection(new Dictionary<string, string?>
                {
                    ["MortgageApi:DevelopmentKey"] = "test-development-key-01234567890123456789",
                    ["CustomerIdentity:TenantId"] = CustomerTenant
                }));
            builder.ConfigureServices(services =>
            {
                ConfigureCustomerAuthentication(services);
                services.AddHttpClient<IMortgageApplicationService, MortgageApiClient>()
                    .ConfigurePrimaryHttpMessageHandler(() => transport);
            });
        });
        using var client = factory.CreateClient(new WebApplicationFactoryClientOptions { AllowAutoRedirect = false });
        var token = Regex.Match(await client.GetStringAsync("/", TestContext.Current.CancellationToken), "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;
        using var start = await client.PostAsync("/application/start", new FormUrlEncodedContent([new("__RequestVerificationToken", token)]), TestContext.Current.CancellationToken);
        using var documents = await client.GetAsync("/application/documents", TestContext.Current.CancellationToken);
        Assert.Equal("/application/review", documents.Headers.Location?.OriginalString);
        var review = await client.GetStringAsync("/application/review", TestContext.Current.CancellationToken);
        token = Regex.Match(review, "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;
        using var first = await client.PostAsync("/application/submit", new FormUrlEncodedContent([new("__RequestVerificationToken", token), new("expectedVersion", "7")]), TestContext.Current.CancellationToken);
        var pending = await first.Content.ReadAsStringAsync(TestContext.Current.CancellationToken);
        Assert.Contains("could not confirm", pending);
        Assert.Contains("class=\"complete\"", Substep(Progress(pending), "Review your application"));
        Assert.Contains("class=\"active\" aria-current=\"step\"", Substep(Progress(pending), "Submit your application"));

        using var recovery = returnHome
            ? await client.GetAsync("/", TestContext.Current.CancellationToken) : await client.PostAsync("/application/submit", new FormUrlEncodedContent([new("__RequestVerificationToken", token), new("expectedVersion", "7")]), TestContext.Current.CancellationToken);
        Assert.Equal("/application/submitted", recovery.Headers.Location?.OriginalString);
        var submitted = await client.GetStringAsync("/application/submitted", TestContext.Current.CancellationToken);
        Assert.Contains(PD.Mortgages.Domain.Types.ApplicationReference.Format(transport.Id), submitted);
        Assert.Contains("has not been sent to a lender", submitted);
        Assert.Contains("no customer notification is sent", submitted);
        Assert.Contains("document checklist", submitted);
        Assert.Contains("/account/applications", submitted);
        var submittedProgress = Progress(submitted);
        Assert.Contains("class=\"complete\"", Stage(submittedProgress, "Review &amp; submit"));
        Assert.Contains("Current:</strong> Application submitted", submittedProgress);
        Assert.Contains("Next:</strong> Supporting documents", submittedProgress);
        Assert.Equal(returnHome ? 1 : 2, transport.SubmissionAttempts);
    }

    [Fact]
    public async Task MissingReceiptRouteDoesNotDiscardPendingSubmission()
    {
        var transport = new LostSubmissionHandler { ReceiptRouteUnavailable = true };
        using var factory = new WebApplicationFactory<WizardController>().WithWebHostBuilder(builder =>
        {
            builder.UseEnvironment("Development");
            builder.ConfigureAppConfiguration((_, configuration) =>
                configuration.AddInMemoryCollection(new Dictionary<string, string?>
                {
                    ["MortgageApi:DevelopmentKey"] = "test-development-key-01234567890123456789",
                    ["CustomerIdentity:TenantId"] = CustomerTenant
                }));
            builder.ConfigureServices(services =>
            {
                ConfigureCustomerAuthentication(services);
                services.AddHttpClient<IMortgageApplicationService, MortgageApiClient>()
                    .ConfigurePrimaryHttpMessageHandler(() => transport);
            });
        });
        using var client = factory.CreateClient(new WebApplicationFactoryClientOptions { AllowAutoRedirect = false });
        var token = Regex.Match(await client.GetStringAsync("/", TestContext.Current.CancellationToken), "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;
        using var start = await client.PostAsync("/application/start", new FormUrlEncodedContent([new("__RequestVerificationToken", token)]), TestContext.Current.CancellationToken);
        using var documents = await client.GetAsync("/application/documents", TestContext.Current.CancellationToken);
        Assert.Equal("/application/review", documents.Headers.Location?.OriginalString);
        var review = await client.GetStringAsync("/application/review", TestContext.Current.CancellationToken);
        token = Regex.Match(review, "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;
        using var submit = await client.PostAsync("/application/submit", new FormUrlEncodedContent([new("__RequestVerificationToken", token), new("expectedVersion", "7")]), TestContext.Current.CancellationToken);

        var home = await client.GetStringAsync("/", TestContext.Current.CancellationToken);
        Assert.Contains("check your saved application", home);
        transport.ReceiptRouteUnavailable = false;
        using var recovered = await client.GetAsync("/", TestContext.Current.CancellationToken);
        Assert.Equal("/application/submitted", recovered.Headers.Location?.OriginalString);
        Assert.Contains(PD.Mortgages.Domain.Types.ApplicationReference.Format(transport.Id), await client.GetStringAsync("/application/submitted", TestContext.Current.CancellationToken));
    }

    [Fact]
    public async Task SubmissionValidationErrorReturnsToReview()
    {
        var transport = new LostSubmissionHandler { RejectSubmission = true };
        using var factory = new WebApplicationFactory<WizardController>().WithWebHostBuilder(builder =>
        {
            builder.UseEnvironment("Development");
            builder.ConfigureAppConfiguration((_, configuration) =>
                configuration.AddInMemoryCollection(new Dictionary<string, string?>
                {
                    ["MortgageApi:DevelopmentKey"] = "test-development-key-01234567890123456789",
                    ["CustomerIdentity:TenantId"] = CustomerTenant
                }));
            builder.ConfigureServices(services =>
            {
                ConfigureCustomerAuthentication(services);
                services.AddHttpClient<IMortgageApplicationService, MortgageApiClient>()
                    .ConfigurePrimaryHttpMessageHandler(() => transport);
            });
        });
        using var client = factory.CreateClient(new WebApplicationFactoryClientOptions { AllowAutoRedirect = false });
        var token = Regex.Match(await client.GetStringAsync("/", TestContext.Current.CancellationToken), "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;
        using var start = await client.PostAsync("/application/start", new FormUrlEncodedContent([new("__RequestVerificationToken", token)]), TestContext.Current.CancellationToken);
        using var documents = await client.GetAsync("/application/documents", TestContext.Current.CancellationToken);
        var review = await client.GetStringAsync("/application/review", TestContext.Current.CancellationToken);
        token = Regex.Match(review, "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;
        using var response = await client.PostAsync("/application/submit", new FormUrlEncodedContent([new("__RequestVerificationToken", token), new("expectedVersion", "7")]), TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        Assert.Contains("Review the applicant details", await response.Content.ReadAsStringAsync(TestContext.Current.CancellationToken));
    }

    [Fact]
    public async Task StartingRequiresPostAndAntiforgeryTokenAndIsRateLimited()
    {
        using var factory = new WebApplicationFactory<WizardController>().WithWebHostBuilder(builder =>
            builder.UseEnvironment("Development"));
        using var client = factory.CreateClient(new WebApplicationFactoryClientOptions
        {
            AllowAutoRedirect = false
        });

        using var get = await client.GetAsync("/application/start", TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.MethodNotAllowed, get.StatusCode);

        for (var index = 0; index < 5; index++)
        {
            using var invalidPost = await client.PostAsync("/application/start", null, TestContext.Current.CancellationToken);
            Assert.Equal(HttpStatusCode.BadRequest, invalidPost.StatusCode);
        }

        using var limitedPost = await client.PostAsync("/application/start", null, TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.TooManyRequests, limitedPost.StatusCode);
    }

    [Theory]
    [InlineData(false)]
    [InlineData(true)]
    public async Task StartingTwiceInTheSameSessionDoesNotCreateAnotherDraft(bool useKestrel)
    {
        var transport = new CreateApplicationHandler();
        using var factory = new WebApplicationFactory<WizardController>().WithWebHostBuilder(builder =>
        {
            builder.UseEnvironment("Development");
            builder.ConfigureAppConfiguration((_, configuration) =>
                configuration.AddInMemoryCollection(new Dictionary<string, string?>
                {
                    ["MortgageApi:DevelopmentKey"] = "test-development-key-01234567890123456789"
                }));
            builder.ConfigureServices(services =>
                services.AddHttpClient<IMortgageApplicationService, MortgageApiClient>()
                    .ConfigurePrimaryHttpMessageHandler(() => transport));
        });
        using var client = CreateSessionTestClient(factory, useKestrel);
        var html = await client.GetStringAsync("/", TestContext.Current.CancellationToken);
        var match = Regex.Match(html, "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"");
        Assert.True(match.Success);

        async Task<HttpResponseMessage> StartAsync() => await client.PostAsync("/application/start",
            new FormUrlEncodedContent([new("__RequestVerificationToken", match.Groups[1].Value)]));

        using var first = await StartAsync();
        using var second = await StartAsync();
        Assert.Equal(HttpStatusCode.Redirect, first.StatusCode);
        Assert.Equal(HttpStatusCode.Redirect, second.StatusCode);
        Assert.Equal("/application/resume", second.Headers.Location?.OriginalString);
        Assert.Equal(1, transport.RequestCount);
    }

    [Fact]
    public async Task SaveProgressReadsTheDraftBeforeUpdatingSessionProgress()
    {
        var transport = new CreateApplicationHandler();
        using var factory = new WebApplicationFactory<WizardController>().WithWebHostBuilder(builder =>
        {
            builder.UseEnvironment("Development");
            builder.ConfigureAppConfiguration((_, configuration) =>
                configuration.AddInMemoryCollection(new Dictionary<string, string?>
                {
                    ["MortgageApi:DevelopmentKey"] = "test-development-key-01234567890123456789"
                }));
            builder.ConfigureServices(services =>
                services.AddHttpClient<IMortgageApplicationService, MortgageApiClient>()
                    .ConfigurePrimaryHttpMessageHandler(() => transport));
        });
        using var client = factory.CreateClient(new WebApplicationFactoryClientOptions { AllowAutoRedirect = false });
        var html = await client.GetStringAsync("/", TestContext.Current.CancellationToken);
        var token = Regex.Match(html, "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;
        using var start = await client.PostAsync("/application/start", new FormUrlEncodedContent([new("__RequestVerificationToken", token)]), TestContext.Current.CancellationToken);
        using var save = await client.PostAsync("/application/save-progress", new FormUrlEncodedContent([new("__RequestVerificationToken", token), new("step", "3")]), TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.Redirect, save.StatusCode);
        Assert.StartsWith("/account/login?returnUrl=%2Fapplication%2Fresume&linkToken=", save.Headers.Location?.OriginalString);
        Assert.Equal(1, transport.ReadCount);
    }

    [Fact]
    public async Task HomeAndResumeRefreshDraftAndOnlyClearUnavailableSessions()
    {
        var transport = new CreateApplicationHandler();
        using var factory = new WebApplicationFactory<WizardController>().WithWebHostBuilder(builder =>
        {
            builder.UseEnvironment("Development");
            builder.ConfigureAppConfiguration((_, configuration) =>
                configuration.AddInMemoryCollection(new Dictionary<string, string?>
                {
                    ["MortgageApi:DevelopmentKey"] = "test-development-key-01234567890123456789"
                }));
            builder.ConfigureServices(services =>
                services.AddHttpClient<IMortgageApplicationService, MortgageApiClient>()
                    .ConfigurePrimaryHttpMessageHandler(() => transport));
        });
        using var client = factory.CreateClient(new WebApplicationFactoryClientOptions { AllowAutoRedirect = false });
        var token = Regex.Match(await client.GetStringAsync("/", TestContext.Current.CancellationToken), "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;
        using var start = await client.PostAsync("/application/start", new FormUrlEncodedContent([new("__RequestVerificationToken", token)]), TestContext.Current.CancellationToken);
        Assert.Contains("Resume your application", await client.GetStringAsync("/", TestContext.Current.CancellationToken));
        using var resume = await client.GetAsync("/application/resume", TestContext.Current.CancellationToken);
        Assert.Equal("/application/qualification", resume.Headers.Location?.OriginalString);
        Assert.Equal(2, transport.ReadCount);

        transport.ReadStatus = HttpStatusCode.Unauthorized;
        var temporaryFailure = await client.GetStringAsync("/", TestContext.Current.CancellationToken);
        Assert.Contains("Resume your application", temporaryFailure);
        Assert.Contains("check your saved application", temporaryFailure);
        using var failedResume = await client.GetAsync("/application/resume", TestContext.Current.CancellationToken);
        Assert.Equal("/", failedResume.Headers.Location?.OriginalString);

        transport.ReadStatus = HttpStatusCode.Forbidden;
        var stale = await client.GetStringAsync("/", TestContext.Current.CancellationToken);
        Assert.DoesNotContain("Resume your application", stale);
    }

    [Fact]
    public async Task StaleCustomerFormShowsConflictAndSendsRenderedVersion()
    {
        var transport = new ConflictApplicationHandler();
        using var factory = new WebApplicationFactory<WizardController>().WithWebHostBuilder(builder =>
        {
            builder.UseEnvironment("Development");
            builder.ConfigureAppConfiguration((_, configuration) =>
                configuration.AddInMemoryCollection(new Dictionary<string, string?>
                {
                    ["MortgageApi:DevelopmentKey"] = "test-development-key-01234567890123456789"
                }));
            builder.ConfigureServices(services =>
                services.AddHttpClient<IMortgageApplicationService, MortgageApiClient>()
                    .ConfigurePrimaryHttpMessageHandler(() => transport));
        });
        using var client = factory.CreateClient(new WebApplicationFactoryClientOptions { AllowAutoRedirect = false });
        var home = await client.GetStringAsync("/", TestContext.Current.CancellationToken);
        var token = Regex.Match(home, "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;
        using var start = await client.PostAsync("/application/start", new FormUrlEncodedContent([new("__RequestVerificationToken", token)]), TestContext.Current.CancellationToken);
        var form = await client.GetStringAsync("/application/qualification", TestContext.Current.CancellationToken);
        Assert.Contains("name=\"expectedVersion\" value=\"7\"", form);
        token = Regex.Match(form, "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;
        using var save = await client.PostAsync("/application/qualification", new FormUrlEncodedContent([
                new("__RequestVerificationToken", token), new("expectedVersion", "7"),
                new("PropertyValue", "300000"), new("Deposit", "30000")
            ]), TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.Conflict, save.StatusCode);
        Assert.Contains("Your changes were not saved", await save.Content.ReadAsStringAsync(TestContext.Current.CancellationToken));
        Assert.Equal("7", transport.Version);
    }

    [Fact]
    public async Task StaleAjaxAssessmentReturnsAnUnderstandableConflict()
    {
        var transport = new ConflictApplicationHandler();
        using var factory = new WebApplicationFactory<WizardController>().WithWebHostBuilder(builder =>
        {
            builder.UseEnvironment("Development");
            builder.ConfigureAppConfiguration((_, configuration) =>
                configuration.AddInMemoryCollection(new Dictionary<string, string?>
                {
                    ["MortgageApi:DevelopmentKey"] = "test-development-key-01234567890123456789"
                }));
            builder.ConfigureServices(services =>
                services.AddHttpClient<IMortgageApplicationService, MortgageApiClient>()
                    .ConfigurePrimaryHttpMessageHandler(() => transport));
        });
        using var client = factory.CreateClient(new WebApplicationFactoryClientOptions { AllowAutoRedirect = false });
        var home = await client.GetStringAsync("/", TestContext.Current.CancellationToken);
        var token = Regex.Match(home, "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;
        using var start = await client.PostAsync("/application/start", new FormUrlEncodedContent([new("__RequestVerificationToken", token)]), TestContext.Current.CancellationToken);
        var page = await client.GetStringAsync("/application/decision-in-principle", TestContext.Current.CancellationToken);
        Assert.Contains("name=\"expectedVersion\" value=\"7\"", page);
        token = Regex.Match(page, "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;
        using var request = new HttpRequestMessage(HttpMethod.Post, "/application/decision-in-principle/assess")
        {
            Content = new FormUrlEncodedContent([new("__RequestVerificationToken", token), new("expectedVersion", "7")])
        };
        request.Headers.Add("X-Requested-With", "XMLHttpRequest");
        using var response = await client.SendAsync(request, TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.Conflict, response.StatusCode);
        Assert.Contains("changed elsewhere", await response.Content.ReadAsStringAsync(TestContext.Current.CancellationToken));
        Assert.Equal("7", transport.Version);
    }

    private sealed class HealthyApiHandler : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken) =>
            Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK));
    }

    private sealed class UnavailableCache : IDistributedCache
    {
        private int callCount;
        public int CallCount => callCount;
        private IOException Failure()
        {
            Interlocked.Increment(ref callCount);
            return new IOException("Session store unavailable.");
        }
        public byte[]? Get(string key) => throw Failure();
        public Task<byte[]?> GetAsync(string key, CancellationToken token = default) => throw Failure();
        public void Refresh(string key) => throw Failure();
        public Task RefreshAsync(string key, CancellationToken token = default) => throw Failure();
        public void Remove(string key) => throw Failure();
        public Task RemoveAsync(string key, CancellationToken token = default) => throw Failure();
        public void Set(string key, byte[] value, DistributedCacheEntryOptions options) => throw Failure();
        public Task SetAsync(string key, byte[] value, DistributedCacheEntryOptions options, CancellationToken token = default) => throw Failure();
    }

    private sealed class WriteFailingCache : IDistributedCache
    {
        public byte[]? Get(string key) => null;
        public Task<byte[]?> GetAsync(string key, CancellationToken token = default) => Task.FromResult<byte[]?>(null);
        public void Refresh(string key) { }
        public Task RefreshAsync(string key, CancellationToken token = default) => Task.CompletedTask;
        public void Remove(string key) { }
        public Task RemoveAsync(string key, CancellationToken token = default) => Task.CompletedTask;
        public void Set(string key, byte[] value, DistributedCacheEntryOptions options) => throw new IOException("Session store unavailable.");
        public Task SetAsync(string key, byte[] value, DistributedCacheEntryOptions options, CancellationToken token = default) =>
            throw new IOException("Session store unavailable.");
    }

    private sealed class LostSubmissionHandler : HttpMessageHandler
    {
        public Guid Id { get; } = Guid.NewGuid();
        public int SubmissionAttempts { get; private set; }
        public string? ConsentRequest { get; private set; }
        public int ApplicationStatus { get; set; }
        public bool RejectSubmission { get; init; }
        public bool ReceiptRouteUnavailable { get; set; }
        public bool DecisionAvailable { get; set; } = true;
        public bool EmptyDraft { get; set; }
        public bool MissingCommitments { get; set; }
        private Guid? submissionKey;

        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            var path = request.RequestUri!.AbsolutePath;
            if (path.EndsWith("/eligible-products", StringComparison.Ordinal))
                return new HttpResponseMessage(HttpStatusCode.OK)
                {
                    Content = new StringContent("[{\"id\":\"fixed-2\",\"name\":\"Fixed\",\"interestRate\":4,\"fee\":0,\"aprc\":4,\"fixedTermYears\":2,\"maximumLoanToValue\":90,\"catalogVersion\":\"test\"}]", Encoding.UTF8, "application/json")
                };
            if (path.EndsWith("/product", StringComparison.Ordinal) && request.Method == HttpMethod.Put)
                return new HttpResponseMessage(HttpStatusCode.NoContent);
            if (path.EndsWith("/consents", StringComparison.Ordinal))
            {
                ConsentRequest = await request.Content!.ReadAsStringAsync(cancellationToken);
                return new HttpResponseMessage(HttpStatusCode.NoContent);
            }
            if (path.EndsWith("/customer-submission", StringComparison.Ordinal))
            {
                var body = JsonDocument.Parse(await request.Content!.ReadAsStringAsync(cancellationToken));
                var key = body.RootElement.GetProperty("submissionKey").GetGuid();
                if (submissionKey is not null) Assert.Equal(submissionKey, key);
                submissionKey = key;
                SubmissionAttempts++;
                if (RejectSubmission)
                    return new HttpResponseMessage(HttpStatusCode.BadRequest)
                    {
                        Content = new StringContent("{\"status\":400,\"detail\":\"Review the applicant details\"}", Encoding.UTF8, "application/problem+json")
                    };
                if (SubmissionAttempts == 1) throw new HttpRequestException("Response was lost.");
                return Receipt();
            }
            if (path.EndsWith("/submission-receipt", StringComparison.Ordinal))
                return submissionKey is null || ReceiptRouteUnavailable ? new HttpResponseMessage(HttpStatusCode.NotFound) : Receipt();
            if (EmptyDraft)
                return new HttpResponseMessage(request.Method == HttpMethod.Post ? HttpStatusCode.Created : HttpStatusCode.OK)
                {
                    Content = new StringContent($"{{\"id\":\"{Id}\",\"version\":7,\"documents\":[]}}", Encoding.UTF8, "application/json")
                };
            var decision = DecisionAvailable
                ? "{\"outcome\":0,\"requestedLoanAmount\":270000,\"assessedAtUtc\":\"2026-01-01T00:00:00Z\"}"
                : "null";
            var commitments = MissingCommitments ? "null" : "1000";
            var json = $"{{\"id\":\"{Id}\",\"version\":7,\"status\":{ApplicationStatus},\"documents\":[],\"propertyValue\":300000,\"deposit\":30000,\"firstName\":\"Jane\",\"lastName\":\"Doe\",\"email\":\"jane@example.com\",\"phoneNumber\":\"07123456789\",\"annualIncome\":100000,\"monthlyCommitments\":{commitments},\"employmentType\":0,\"consentsRecorded\":true,\"selectedProductId\":\"fixed-2\",\"decisionInPrinciple\":{decision}}}";
            return new HttpResponseMessage(request.Method == HttpMethod.Post ? HttpStatusCode.Created : HttpStatusCode.OK)
            {
                Content = new StringContent(json, Encoding.UTF8, "application/json")
            };
        }

        private HttpResponseMessage Receipt() => new(HttpStatusCode.OK)
        {
            Content = new StringContent($"{{\"reference\":\"{Id}\",\"submittedAt\":\"2026-01-01T00:00:00Z\"}}", Encoding.UTF8, "application/json")
        };
    }

    private sealed class ConflictApplicationHandler : HttpMessageHandler
    {
        private readonly Guid id = Guid.NewGuid();
        public string? Version { get; private set; }

        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            if (request.Method == HttpMethod.Put || request.RequestUri!.AbsolutePath.EndsWith("/decision", StringComparison.Ordinal))
            {
                Version = request.Headers.GetValues("X-Expected-Version").Single();
                return Task.FromResult(new HttpResponseMessage(HttpStatusCode.Conflict)
                {
                    Content = new StringContent("{\"type\":\"urn:pd-mortgages:concurrency-conflict\",\"status\":409}", Encoding.UTF8, "application/problem+json")
                });
            }

            return Task.FromResult(new HttpResponseMessage(request.Method == HttpMethod.Post ? HttpStatusCode.Created : HttpStatusCode.OK)
            {
                Content = new StringContent($"{{\"id\":\"{id}\",\"version\":7,\"documents\":[],\"propertyValue\":300000,\"deposit\":30000,\"firstName\":\"Jane\",\"lastName\":\"Doe\",\"email\":\"jane@example.com\",\"phoneNumber\":\"07123456789\",\"annualIncome\":100000,\"monthlyCommitments\":1000,\"employmentType\":0,\"consentsRecorded\":true}}", Encoding.UTF8, "application/json")
            });
        }
    }

    private sealed class CreateApplicationHandler : HttpMessageHandler
    {
        public int RequestCount { get; private set; }
        public int ReadCount { get; private set; }
        public HttpStatusCode ReadStatus { get; set; } = HttpStatusCode.OK;

        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            RequestCount++;
            if (request.Method == HttpMethod.Get) ReadCount++;
            if (request.Method == HttpMethod.Get && ReadStatus != HttpStatusCode.OK)
            {
                return Task.FromResult(new HttpResponseMessage(ReadStatus)
                {
                    Content = new StringContent("{\"type\":\"urn:pd-mortgages:application-unavailable\"}", Encoding.UTF8, "application/problem+json")
                });
            }
            return Task.FromResult(new HttpResponseMessage(HttpStatusCode.Created)
            {
                Content = new StringContent(
                    $"{{\"id\":\"{Guid.NewGuid()}\",\"documents\":[]}}",
                    Encoding.UTF8,
                    "application/json")
            });
        }
    }
}
