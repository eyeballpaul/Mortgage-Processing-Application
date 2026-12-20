using System.Net;
using System.Security.Claims;
using System.Text;
using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.RegularExpressions;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.DependencyInjection.Extensions;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;
using PD.Mortgages.Abstractions.Services;
using PD.Mortgages.Application.Services;
using PD.Mortgages.Client;
using PD.Mortgages.Staff.Web.Controllers;
using PD.Mortgages.Staff.Web.Security;
using PD.Mortgages.Domain.Types;

namespace PD.Mortgages.Tests;

public sealed class StaffConcurrencyWebTests
{
    [Fact]
    public void ActorLabelsShowNamesWithoutExposingUnknownIdentifiers()
    {
        var tenant = Guid.NewGuid();
        var subject = Guid.NewGuid();
        var user = new ClaimsPrincipal(new ClaimsIdentity([
            new Claim(StaffAuthorization.TenantIdClaim, tenant.ToString()),
            new Claim(StaffAuthorization.ObjectIdClaim, subject.ToString()),
            new Claim(ClaimTypes.Name, "Current staff")
        ], "Test"));
        Assert.Equal("Current staff", StaffActorDisplay.Format($"{tenant:D}:{subject:D}", null, user));
        Assert.Equal("Recorded staff", StaffActorDisplay.Format("other", "Recorded staff", user));
        Assert.Equal("Staff member unavailable", StaffActorDisplay.Format("other", null, user));
        Assert.Equal("Demo data", StaffActorDisplay.Format("fictional-prototype-seed", null, user));
        Assert.Equal("Customer", StaffActorDisplay.Format("session:example", null, user));
    }

    [Fact]
    public async Task AuditLookupAcceptsReferenceAndLegacyId()
    {
        var transport = new ConflictHandler();
        using var factory = CreateFactory(transport);
        using var client = factory.CreateClient(new WebApplicationFactoryClientOptions { AllowAutoRedirect = false });
        foreach (var reference in new[] { ApplicationReference.Format(transport.Id), transport.Id.ToString() })
        {
            using var response = await client.GetAsync($"/applications/audit?id={reference}", TestContext.Current.CancellationToken);
            Assert.Equal(HttpStatusCode.Redirect, response.StatusCode);
            Assert.Equal($"/applications/{transport.Id}/audit", response.Headers.Location?.OriginalString);
        }
    }

    [Fact]
    public async Task StaffReplicaRequestLimitDoesNotBlockPlatformProbes()
    {
        using var factory = CreateFactory(new ConflictHandler());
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
    public async Task StaffSeesTemporaryUnavailableWhenApiIsUnavailable()
    {
        using var factory = CreateFactory(new ConflictHandler { Unavailable = true });
        using var client = factory.CreateClient();
        using var response = await client.GetAsync("/", TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.ServiceUnavailable, response.StatusCode);
        Assert.Contains("temporarily unavailable", await response.Content.ReadAsStringAsync(TestContext.Current.CancellationToken), StringComparison.OrdinalIgnoreCase);
    }

    [Fact]
    public async Task StartingStaffDraftRequiresPostAndAntiforgeryToken()
    {
        var transport = new ConflictHandler();
        using var factory = CreateFactory(transport);
        using var client = factory.CreateClient(new WebApplicationFactoryClientOptions { AllowAutoRedirect = false });

        Assert.Equal(HttpStatusCode.NotFound, (await client.GetAsync("/applications/start", TestContext.Current.CancellationToken)).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await client.PostAsync("/applications/start", null, TestContext.Current.CancellationToken)).StatusCode);
        Assert.Equal(0, transport.CreationCount);
        var page = await client.GetStringAsync("/account/access-denied", TestContext.Current.CancellationToken);
        var token = Regex.Match(page, "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;
        using var response = await client.PostAsync("/applications/start", new FormUrlEncodedContent([new("__RequestVerificationToken", token)]), TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.Redirect, response.StatusCode);
        Assert.Equal(1, transport.CreationCount);
    }

    [Fact]
    public async Task DashboardShowsDocumentReviewActionAndUnverifiedCount()
    {
        var transport = new ConflictHandler { Submitted = true, IncludeDocuments = true };
        using var factory = CreateFactory(transport);
        using var client = factory.CreateClient();

        var page = await client.GetStringAsync("/", TestContext.Current.CancellationToken);

        Assert.Contains("Show submitted applications", page);
        Assert.Contains($"applications/{transport.Id}/document-review", page);
        Assert.Contains("3 uploaded; 3 not verified", page);
    }

    [Fact]
    public async Task SubmittedViewShowsSnapshotWithoutFetchingLiveProducts()
    {
        var transport = new ConflictHandler { Submitted = true };
        using var factory = CreateFactory(transport);
        using var client = factory.CreateClient();

        var page = await client.GetStringAsync($"/applications/{transport.Id}", TestContext.Current.CancellationToken);

        Assert.Contains("Historic fixed", page);
        Assert.Contains("4.25%", page);
        Assert.Equal(0, transport.ProductLookupCount);
    }

    [Fact]
    public async Task DocumentReviewShowsChecklistAndRequiresVerificationInputs()
    {
        var transport = new ConflictHandler { Submitted = true };
        using var factory = CreateFactory(transport);
        using var client = factory.CreateClient(new WebApplicationFactoryClientOptions { AllowAutoRedirect = false });
        var path = $"/applications/{transport.Id}/document-review";
        var page = await client.GetStringAsync(path, TestContext.Current.CancellationToken);
        Assert.Contains("Proof of address", page);
        Assert.Contains("Proof of income", page);
        Assert.Contains("Proof of identity", page);
        Assert.Contains("Automatic analysis is experimental", page);
        var token = Regex.Match(page, "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;
        using var response = await client.PostAsync($"{path}/{Guid.NewGuid()}/verification",
            new FormUrlEncodedContent([new("__RequestVerificationToken", token), new("expectedVersion", "7")]),
            TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
        Assert.Null(transport.Version);
    }

    [Theory]
    [InlineData(false, "Document review saved; verify it after checking the document.")]
    [InlineData(true, "Document marked as verified.")]
    public async Task DocumentReviewConfirmationAppearsOnce(bool verify, string message)
    {
        var transport = new ConflictHandler { Submitted = true, IncludeDocuments = true, AcceptDocumentReview = true };
        using var factory = CreateFactory(transport);
        using var client = factory.CreateClient(new WebApplicationFactoryClientOptions { AllowAutoRedirect = false });
        var reviewPath = $"/applications/{transport.Id}/document-review";
        var page = await client.GetStringAsync(reviewPath, TestContext.Current.CancellationToken);
        var token = Regex.Match(page, "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;
        var form = new List<KeyValuePair<string, string>>
        {
            new("__RequestVerificationToken", token),
            new("expectedVersion", "7")
        };
        form.Add(verify ? new("verified", "true") : new("type", "ProofOfAddress"));
        var action = verify ? "/verification" : "";

        using var response = await client.PostAsync($"{reviewPath}/{transport.DocumentId}{action}",
            new FormUrlEncodedContent(form), TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.Redirect, response.StatusCode);
        page = WebUtility.HtmlDecode(await client.GetStringAsync(response.Headers.Location, TestContext.Current.CancellationToken));
        Assert.Single(Regex.Matches(page, Regex.Escape(message)).Cast<Match>());
        Assert.DoesNotContain(message, await client.GetStringAsync(reviewPath, TestContext.Current.CancellationToken));
    }

    [Fact]
    public async Task DocumentAnalysisRequiresAntiforgeryAndCarriesVersion()
    {
        var transport = new ConflictHandler { Submitted = true };
        using var factory = CreateFactory(transport);
        using var client = factory.CreateClient(new WebApplicationFactoryClientOptions { AllowAutoRedirect = false });
        var reviewPath = $"/applications/{transport.Id}/document-review";
        var analysisPath = $"{reviewPath}/{Guid.NewGuid()}/analysis";
        using var rejected = await client.PostAsync(analysisPath, new FormUrlEncodedContent([new("expectedVersion", "7")]),
            TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.BadRequest, rejected.StatusCode);
        Assert.Null(transport.Version);
        var page = await client.GetStringAsync(reviewPath, TestContext.Current.CancellationToken);
        var token = Regex.Match(page, "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;
        using var response = await client.PostAsync(analysisPath,
            new FormUrlEncodedContent([new("__RequestVerificationToken", token), new("expectedVersion", "7")]),
            TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.Redirect, response.StatusCode);
        Assert.Equal("7", transport.Version);
    }

    [Fact]
    public async Task DocumentReviewShowsSavedAnalysisForEachDocument()
    {
        var transport = new ConflictHandler { Submitted = true, IncludeDocuments = true };
        using var factory = CreateFactory(transport);
        using var client = factory.CreateClient();

        var page = await client.GetStringAsync($"/applications/{transport.Id}/document-review", TestContext.Current.CancellationToken);

        var classified = page[page.IndexOf($"id=\"document-{transport.DocumentId}\"", StringComparison.Ordinal)..
            page.IndexOf($"id=\"document-{transport.UnclassifiedDocumentId}\"", StringComparison.Ordinal)];
        Assert.Contains("Assigned type:</strong> Proof of address", classified);
        Assert.Contains($"classifier score {0.68.ToString("P1")}", WebUtility.HtmlDecode(classified));
        Assert.Contains("Address: 1 Example Street", classified);
        Assert.Contains("Document date: Not found", classified);
        Assert.Contains("Not verified", classified);
        var unclassified = page[page.IndexOf($"id=\"document-{transport.UnclassifiedDocumentId}\"", StringComparison.Ordinal)..
            page.IndexOf($"id=\"document-{transport.UnreviewedDocumentId}\"", StringComparison.Ordinal)];
        Assert.Contains("No type was assigned", unclassified);
        Assert.Contains("threshold in effect at the time", unclassified);
        Assert.Contains("Values were not extracted", unclassified);
        var unreviewed = page[page.IndexOf($"id=\"document-{transport.UnreviewedDocumentId}\"", StringComparison.Ordinal)..];
        Assert.Contains("No analysis result is saved with this review", unreviewed);
    }

    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public async Task AnalysisOutcomeAppearsOnTheAffectedDocument(bool rejected)
    {
        var transport = new ConflictHandler { Submitted = true, IncludeDocuments = true, RejectAnalysis = rejected };
        using var factory = CreateFactory(transport);
        using var client = factory.CreateClient(new WebApplicationFactoryClientOptions { AllowAutoRedirect = false });
        var reviewPath = $"/applications/{transport.Id}/document-review";
        var page = await client.GetStringAsync(reviewPath, TestContext.Current.CancellationToken);
        var token = Regex.Match(page, "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;

        using var response = await client.PostAsync($"{reviewPath}/{transport.UnclassifiedDocumentId}/analysis",
            new FormUrlEncodedContent([new("__RequestVerificationToken", token), new("expectedVersion", "7")]),
            TestContext.Current.CancellationToken);

        Assert.EndsWith($"#document-{transport.UnclassifiedDocumentId}", response.Headers.Location!.OriginalString);
        page = await client.GetStringAsync(response.Headers.Location, TestContext.Current.CancellationToken);
        var first = page[..page.IndexOf($"id=\"document-{transport.UnclassifiedDocumentId}\"", StringComparison.Ordinal)];
        var affected = page[page.IndexOf($"id=\"document-{transport.UnclassifiedDocumentId}\"", StringComparison.Ordinal)..];
        var message = rejected ? "Analysis could not be completed" : "Analysis complete.";
        Assert.DoesNotContain(message, first);
        Assert.Contains(message, affected);
        if (rejected) Assert.Contains("PDFs with one or two pages only", affected);
        Assert.Contains("No type was assigned", affected);
    }

    [Fact]
    public async Task DraftDocumentsLinkToReviewAndBack()
    {
        var transport = new ConflictHandler();
        using var factory = CreateFactory(transport);
        using var client = factory.CreateClient();
        var step = await client.GetStringAsync($"/applications/{transport.Id}/step/1", TestContext.Current.CancellationToken);
        Assert.Contains($"/applications/{transport.Id}/document-review", step);
        var review = await client.GetStringAsync($"/applications/{transport.Id}/document-review", TestContext.Current.CancellationToken);
        Assert.Contains($"/applications/{transport.Id}/step/1", review);
    }

    [Fact]
    public async Task FreshStaffDraftShowsGroupedProgressWithoutForwardLinks()
    {
        var transport = new ConflictHandler { FreshDraft = true };
        using var factory = CreateFactory(transport);
        using var client = factory.CreateClient();

        var page = await client.GetStringAsync($"/applications/{transport.Id}/step/1", TestContext.Current.CancellationToken);
        var progress = ProgressNavigation(page);

        Assert.Contains("Details steps", progress);
        Assert.Contains("Assessment &amp; mortgage", progress);
        Assert.Contains("Optional", progress);
        Assert.Contains("none added", progress);
        Assert.DoesNotContain("completed", progress);
        Assert.DoesNotContain($"href=\"/applications/{transport.Id}/step/", progress);
        Assert.Contains("does not save changes", progress);
    }

    [Fact]
    public async Task InvalidatedStaffDataKeepsForwardNavigationLocked()
    {
        var transport = new ConflictHandler { MissingCommitments = true, DecisionAvailable = true };
        using var factory = CreateFactory(transport);
        using var client = factory.CreateClient(new WebApplicationFactoryClientOptions { AllowAutoRedirect = false });

        using var blocked = await client.GetAsync($"/applications/{transport.Id}/step/8", TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.Redirect, blocked.StatusCode);
        Assert.EndsWith("/step/3", blocked.Headers.Location!.OriginalString);
        var page = await client.GetStringAsync(blocked.Headers.Location, TestContext.Current.CancellationToken);
        var progress = ProgressNavigation(page);

        Assert.Contains($"href=\"/applications/{transport.Id}/step/1\"", progress);
        Assert.Contains($"href=\"/applications/{transport.Id}/step/2\"", progress);
        Assert.DoesNotContain($"href=\"/applications/{transport.Id}/step/4\"", progress);
        Assert.DoesNotContain($"href=\"/applications/{transport.Id}/step/5\"", progress);
    }

    [Fact]
    public async Task MissingDecisionDoesNotMarkAnOldMortgageSelectionComplete()
    {
        var transport = new ConflictHandler();
        using var factory = CreateFactory(transport);
        using var client = factory.CreateClient(new WebApplicationFactoryClientOptions { AllowAutoRedirect = false });

        var page = await client.GetStringAsync($"/applications/{transport.Id}/step/5", TestContext.Current.CancellationToken);
        var progress = ProgressNavigation(page);
        var substeps = progress[progress.IndexOf("<ol class=\"staff-substeps\"", StringComparison.Ordinal)..];
        Assert.DoesNotContain("class=\"complete\"", substeps);
        Assert.DoesNotContain($"href=\"/applications/{transport.Id}/step/6\"", substeps);

        var token = Regex.Match(page, "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;
        using var response = await client.PostAsync($"/applications/{transport.Id}/step/8",
            new FormUrlEncodedContent([new("__RequestVerificationToken", token), new("ExpectedVersion", "7")]),
            TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.Redirect, response.StatusCode);
        Assert.EndsWith("/step/5", response.Headers.Location!.OriginalString);
        Assert.Null(transport.Version);
    }

    [Theory]
    [InlineData(false, "none added")]
    [InlineData(true, "3 added")]
    public async Task ReviewShowsSavedStagesAndHonestOptionalDocumentStatus(bool includeDocuments, string documentStatus)
    {
        var transport = new ConflictHandler { DecisionAvailable = true, IncludeDocuments = includeDocuments };
        using var factory = CreateFactory(transport);
        using var client = factory.CreateClient(new WebApplicationFactoryClientOptions { AllowAutoRedirect = false });

        var page = await client.GetStringAsync($"/applications/{transport.Id}/step/8", TestContext.Current.CancellationToken);
        var progress = ProgressNavigation(page);
        Assert.Contains($"href=\"/applications/{transport.Id}/step/1\"", progress);
        Assert.Contains($"href=\"/applications/{transport.Id}/step/5\"", progress);
        Assert.Contains($"href=\"/applications/{transport.Id}/step/7\"", progress);
        Assert.Contains(documentStatus, progress);
        Assert.Contains("Review &amp; submit steps", progress);
        Assert.Contains(">Submit</span>", progress);
        Assert.DoesNotMatch(@"Documents</a>\s*<span class=""visually-hidden""> \(completed\)", progress);

        var details = ProgressNavigation(await client.GetStringAsync($"/applications/{transport.Id}/step/1", TestContext.Current.CancellationToken));
        Assert.Contains($"href=\"/applications/{transport.Id}/step/4\"", details);
        Assert.Contains($"href=\"/applications/{transport.Id}/step/5\"", details);
        using var assessment = await client.GetAsync($"/applications/{transport.Id}/step/5", TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.OK, assessment.StatusCode);
    }

    private static string ProgressNavigation(string page)
    {
        var start = page.IndexOf("<nav class=\"staff-wizard-progress\"", StringComparison.Ordinal);
        Assert.True(start >= 0);
        var end = page.IndexOf("</nav>", start, StringComparison.Ordinal);
        Assert.True(end >= 0);
        return page[start..end];
    }

    [Fact]
    public async Task StaffFormCarriesVersionAndReportsConflict()
    {
        var transport = new ConflictHandler();
        using var factory = CreateFactory(transport);
        using var client = factory.CreateClient(new WebApplicationFactoryClientOptions { AllowAutoRedirect = false });
        var path = $"/applications/{transport.Id}/step/1";
        var page = await client.GetStringAsync(path, TestContext.Current.CancellationToken);
        Assert.Contains("name=\"ExpectedVersion\"", page);
        Assert.Contains("value=\"7\"", page);
        var token = Regex.Match(page, "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;
        using var response = await client.PostAsync(path, new FormUrlEncodedContent([
            new("__RequestVerificationToken", token), new("ExpectedVersion", "7"),
            new("PropertyValue", "300000"), new("Deposit", "30000")
        ]), TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.Conflict, response.StatusCode);
        Assert.Contains("Your changes were not saved", await response.Content.ReadAsStringAsync(TestContext.Current.CancellationToken));
        Assert.Equal("7", transport.Version);
    }

    [Fact]
    public async Task StaffAjaxAssessmentCarriesVersionAndReportsConflict()
    {
        var transport = new ConflictHandler();
        using var factory = CreateFactory(transport);
        using var client = factory.CreateClient(new WebApplicationFactoryClientOptions { AllowAutoRedirect = false });
        var page = await client.GetStringAsync($"/applications/{transport.Id}/step/5", TestContext.Current.CancellationToken);
        Assert.Contains("name=\"ExpectedVersion\"", page);
        var token = Regex.Match(page, "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;
        using var request = new HttpRequestMessage(HttpMethod.Post, $"/applications/{transport.Id}/decision-in-principle")
        {
            Content = new FormUrlEncodedContent([new("__RequestVerificationToken", token), new("expectedVersion", "7")])
        };
        request.Headers.Add("X-Requested-With", "XMLHttpRequest");
        using var response = await client.SendAsync(request, TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.Conflict, response.StatusCode);
        Assert.Contains("changed elsewhere", await response.Content.ReadAsStringAsync(TestContext.Current.CancellationToken));
        Assert.Equal("7", transport.Version);
    }

    private static WebApplicationFactory<ApplicationWizardController> CreateFactory(ConflictHandler transport) =>
        new WebApplicationFactory<ApplicationWizardController>().WithWebHostBuilder(builder =>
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
                ["MortgageApi:Scope"] = "api://22222222-2222-2222-2222-222222222222/Mortgage.Staff"
            }));
            builder.ConfigureServices(services =>
            {
                services.AddAuthentication(options =>
                {
                    options.DefaultAuthenticateScheme = "Test";
                    options.DefaultChallengeScheme = "Test";
                }).AddScheme<AuthenticationSchemeOptions, TestAuthenticationHandler>("Test", _ => { });
                services.RemoveAll<IMortgageApiCredentials>();
                services.AddScoped<IMortgageApiCredentials, TestCredentials>();
                services.AddHttpClient<IMortgageApplicationService, MortgageApiClient>()
                    .ConfigurePrimaryHttpMessageHandler(() => transport);
                services.AddHttpClient<IMortgageDocumentReviewService, MortgageApiClient>()
                    .ConfigurePrimaryHttpMessageHandler(() => transport);
                services.AddHttpClient<IMortgageDocumentAnalysisService, MortgageApiClient>()
                    .ConfigurePrimaryHttpMessageHandler(() => transport);
            });
        });

    private sealed class TestCredentials : IMortgageApiCredentials
    {
        public Task ApplyAsync(HttpRequestMessage request, CancellationToken cancellationToken) => Task.CompletedTask;
    }

    private sealed class TestAuthenticationHandler(
        IOptionsMonitor<AuthenticationSchemeOptions> options, ILoggerFactory logger, UrlEncoder encoder)
        : AuthenticationHandler<AuthenticationSchemeOptions>(options, logger, encoder)
    {
        protected override Task<AuthenticateResult> HandleAuthenticateAsync()
        {
            var identity = new ClaimsIdentity([
                new Claim(ClaimTypes.Name, "Staff"),
                new Claim(ClaimTypes.Role, StaffAuthorization.StaffRole),
                new Claim(StaffAuthorization.TenantIdClaim, "tenant"),
                new Claim(StaffAuthorization.ObjectIdClaim, "employee")
            ], Scheme.Name);
            return Task.FromResult(AuthenticateResult.Success(new AuthenticationTicket(new ClaimsPrincipal(identity), Scheme.Name)));
        }
    }

    private sealed class ConflictHandler : HttpMessageHandler
    {
        public Guid Id { get; } = Guid.NewGuid();
        public Guid DocumentId { get; } = Guid.NewGuid();
        public Guid UnclassifiedDocumentId { get; } = Guid.NewGuid();
        public Guid UnreviewedDocumentId { get; } = Guid.NewGuid();
        public string? Version { get; private set; }
        public bool Submitted { get; init; }
        public bool Unavailable { get; init; }
        public bool IncludeDocuments { get; init; }
        public bool RejectAnalysis { get; init; }
        public bool AcceptDocumentReview { get; init; }
        public bool FreshDraft { get; init; }
        public bool MissingCommitments { get; init; }
        public bool DecisionAvailable { get; init; }
        public int CreationCount { get; private set; }
        public int ProductLookupCount { get; private set; }

        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            if (Unavailable)
                return Task.FromResult(new HttpResponseMessage(HttpStatusCode.ServiceUnavailable));
            if (request.Method == HttpMethod.Post && request.RequestUri!.AbsolutePath.EndsWith("/staff", StringComparison.Ordinal))
                CreationCount++;
            if (request.RequestUri!.AbsolutePath.EndsWith("/eligible-products", StringComparison.Ordinal))
            {
                ProductLookupCount++;
                return Task.FromResult(new HttpResponseMessage(HttpStatusCode.ServiceUnavailable));
            }
            if (request.Method == HttpMethod.Get && request.RequestUri!.AbsolutePath.EndsWith("/document-reviews", StringComparison.Ordinal))
                return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK)
                {
                    Content = new StringContent(IncludeDocuments
                        ? JsonSerializer.Serialize(new
                        {
                            applicationVersion = 7,
                            reviews = new object[]
                            {
                                new { documentId = DocumentId, type = 1, values = new Dictionary<string, string> { ["Address"] = "1 Example Street" }, analysis = new { classifierId = "test-classifier", confidence = 0.68, analyzedAtUtc = "2026-01-01T00:00:00Z" } },
                                new { documentId = UnclassifiedDocumentId, type = 0, values = new Dictionary<string, string>(), analysis = new { classifierId = "test-classifier", confidence = 0.45, analyzedAtUtc = "2026-01-01T00:00:00Z" } }
                            }
                        })
                        : "{\"applicationVersion\":7,\"reviews\":[]}", Encoding.UTF8, "application/json")
                });
            if (request.Method == HttpMethod.Post && request.RequestUri!.AbsolutePath.EndsWith("/analysis", StringComparison.Ordinal))
            {
                Version = request.Headers.GetValues("X-Expected-Version").Single();
                if (RejectAnalysis)
                    return Task.FromResult(new HttpResponseMessage(HttpStatusCode.BadRequest)
                    {
                        Content = new StringContent("{\"type\":\"about:blank\",\"detail\":\"Document analysis accepts PDFs with one or two pages only.\"}", Encoding.UTF8, "application/problem+json")
                    });
                return Task.FromResult(new HttpResponseMessage(HttpStatusCode.NoContent));
            }
            if (AcceptDocumentReview && request.Method == HttpMethod.Put &&
                request.RequestUri!.AbsolutePath.Contains("/document-reviews/", StringComparison.Ordinal))
                return Task.FromResult(new HttpResponseMessage(HttpStatusCode.NoContent));
            if (request.Method == HttpMethod.Put || request.RequestUri!.AbsolutePath.EndsWith("/decision", StringComparison.Ordinal))
            {
                Version = request.Headers.GetValues("X-Expected-Version").Single();
                return Task.FromResult(new HttpResponseMessage(HttpStatusCode.Conflict)
                {
                    Content = new StringContent("{\"type\":\"urn:pd-mortgages:concurrency-conflict\",\"status\":409}", Encoding.UTF8, "application/problem+json")
                });
            }
            var documents = IncludeDocuments
                ? JsonSerializer.Serialize(new[]
                {
                    new { id = DocumentId, fileName = "address.pdf", sizeInBytes = 100, uploadedAtUtc = "2026-01-01T00:00:00Z" },
                    new { id = UnclassifiedDocumentId, fileName = "identity.pdf", sizeInBytes = 100, uploadedAtUtc = "2026-01-01T00:00:00Z" },
                    new { id = UnreviewedDocumentId, fileName = "income.pdf", sizeInBytes = 100, uploadedAtUtc = "2026-01-01T00:00:00Z" }
                })
                : "[]";
            var decision = DecisionAvailable
                ? "{\"outcome\":0,\"requestedLoanAmount\":270000,\"assessedAtUtc\":\"2026-01-01T00:00:00Z\"}"
                : "null";
            var commitments = MissingCommitments ? "null" : "1000";
            var application = FreshDraft
                ? $"{{\"id\":\"{Id}\",\"version\":7,\"status\":0,\"documents\":[]}}"
                : $"{{\"id\":\"{Id}\",\"version\":7,\"status\":{(Submitted ? 1 : 0)},\"documents\":{documents},\"propertyValue\":300000,\"deposit\":30000,\"firstName\":\"Jane\",\"lastName\":\"Doe\",\"email\":\"jane@example.com\",\"phoneNumber\":\"07123456789\",\"annualIncome\":100000,\"monthlyCommitments\":{commitments},\"employmentType\":0,\"consentsRecorded\":true,\"selectedProductId\":\"fixed-2\",\"decisionInPrinciple\":{decision},\"selectedProduct\":{{\"id\":\"fixed-2\",\"name\":\"Historic fixed\",\"interestRate\":4.25,\"fee\":999,\"aprc\":5,\"fixedTermYears\":2,\"maximumLoanToValue\":90,\"catalogVersion\":\"original\"}}}}";
            if (request.Method == HttpMethod.Get && request.RequestUri!.AbsolutePath.EndsWith("/staff", StringComparison.Ordinal))
                application = $"{{\"applications\":[{application}],\"totalCount\":1,\"page\":1,\"pageSize\":25}}";
            return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK)
            {
                Content = new StringContent(application, Encoding.UTF8, "application/json")
            });
        }
    }
}
