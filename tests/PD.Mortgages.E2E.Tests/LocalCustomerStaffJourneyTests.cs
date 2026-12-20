using Microsoft.EntityFrameworkCore;
using PD.Mortgages.Domain.Types.Enums;
using PD.Mortgages.Infrastructure.Persistence;

namespace PD.Mortgages.E2E.Tests;

[CollectionDefinition("Isolated browser journey", DisableParallelization = true)]
public sealed class IsolatedBrowserJourneyCollection;

[Collection("Isolated browser journey")]
public sealed class LocalCustomerStaffJourneyTests
{
    public static bool InteractiveEnabled =>
        string.Equals(Environment.GetEnvironmentVariable("E2E_INTERACTIVE_LOCAL"), "true", StringComparison.OrdinalIgnoreCase);

    public static bool SimulatedEnabled =>
        string.Equals(Environment.GetEnvironmentVariable("E2E_SIMULATED_LOCAL"), "true", StringComparison.OrdinalIgnoreCase);

    public static bool SimulatedSqlEnabled =>
        string.Equals(Environment.GetEnvironmentVariable("E2E_SIMULATED_SQL"), "true", StringComparison.OrdinalIgnoreCase);

    [Fact(SkipUnless = nameof(InteractiveEnabled), Skip = "Set E2E_INTERACTIVE_LOCAL=true to run the interactive localhost journey.")]
    public async Task CustomerSubmitsDocumentAndStaffVerifiesIt()
    {
        var customerUrl = LocalOrigin("E2E_CUSTOMER_BASE_URL", 7136);
        var staffUrl = LocalOrigin("E2E_STAFF_BASE_URL", 7241);
        await RunJourneyAsync(customerUrl, staffUrl, headless: false);
    }

    [Fact(SkipUnless = nameof(SimulatedEnabled), Skip = "Set E2E_SIMULATED_LOCAL=true to run the isolated simulated-identity journey.")]
    public async Task SimulatedCustomerSubmitsDocumentAndStaffVerifiesIt()
    {
        await using var environment = await SimulatedJourneyEnvironment.StartAsync();
        await environment.VerifyStaffAuthorizationAsync();
        await RunJourneyAsync(environment.CustomerUrl, environment.StaffUrl, headless: true);
    }

    [Fact(SkipUnless = nameof(SimulatedSqlEnabled), Skip = "Set E2E_SIMULATED_SQL=true to run the disposable SQL browser journey.")]
    [Trait("Category", "SqlBrowser")]
    public async Task SqlCustomerSubmitsDocumentAndStaffVerifiesIt()
    {
        var connectionString = Environment.GetEnvironmentVariable("E2E_SQL_CONNECTION");
        Assert.False(string.IsNullOrWhiteSpace(connectionString), "E2E_SQL_CONNECTION must point to a disposable local SQL database.");
        await using var environment = await SimulatedJourneyEnvironment.StartAsync(connectionString);
        await environment.VerifyStaffAuthorizationAsync();
        var journey = await RunJourneyAsync(environment.CustomerUrl, environment.StaffUrl, headless: true);

        var options = new DbContextOptionsBuilder<MortgageDbContext>().UseSqlServer(connectionString).Options;
        await using var database = new MortgageDbContext(options);
        var application = Assert.Single(await database.Applications.ToListAsync(TestContext.Current.CancellationToken));
        Assert.Equal(ApplicationStatus.Submitted, application.Status);
        Assert.Contains(journey.DocumentName, application.SnapshotJson);
        Assert.Single(await database.SubmissionOutbox.Where(entry => entry.ApplicationId == application.Id)
            .ToListAsync(TestContext.Current.CancellationToken));

        await VerifyOtherCustomerCannotOpenOrDownloadAsync(environment.CustomerUrl, application.Id, journey);
        var documentId = Guid.Parse(Path.GetFileName(journey.DocumentPath));
        await environment.VerifyOtherCustomerCannotReadDocumentAsync(application.Id, documentId);
    }

    [Fact(SkipUnless = nameof(SimulatedSqlEnabled), Skip = "Set E2E_SIMULATED_SQL=true to run the disposable SQL browser journey.")]
    [Trait("Category", "SqlBrowser")]
    public async Task SqlCustomerRecoversAfterSubmissionResponseIsLost()
    {
        var serverConnection = Environment.GetEnvironmentVariable("E2E_SQL_CONNECTION");
        Assert.False(string.IsNullOrWhiteSpace(serverConnection), "E2E_SQL_CONNECTION must point to a disposable local SQL database.");
        var connectionString = SimulatedJourneyEnvironment.CreateIsolatedSqlConnection(serverConnection);

        await using var environment = await SimulatedJourneyEnvironment.StartAsync(connectionString, loseSubmissionResponse: true);
        Guid? committedApplicationId = null;
        await RunJourneyAsync(environment.CustomerUrl, environment.StaffUrl, headless: true,
            afterLostSubmission: async () => committedApplicationId = await AssertSingleSubmissionAsync(connectionString));
        environment.VerifySubmissionWasRetried();
        Assert.NotNull(committedApplicationId);
        Assert.Equal(committedApplicationId, await AssertSingleSubmissionAsync(connectionString));
    }

    [Fact(SkipUnless = nameof(SimulatedSqlEnabled), Skip = "Set E2E_SIMULATED_SQL=true to run the disposable SQL browser journey.")]
    [Trait("Category", "SqlBrowser")]
    public async Task SqlStaffCorrectsSubmittedApplicationAndReviewsFinancialChanges()
    {
        var serverConnection = Environment.GetEnvironmentVariable("E2E_SQL_CONNECTION");
        Assert.False(string.IsNullOrWhiteSpace(serverConnection), "E2E_SQL_CONNECTION must point to a disposable local SQL database.");
        var connectionString = SimulatedJourneyEnvironment.CreateIsolatedSqlConnection(serverConnection);
        await using var environment = await SimulatedJourneyEnvironment.StartAsync(connectionString);
        await RunJourneyAsync(environment.CustomerUrl, environment.StaffUrl, headless: true, correctSubmittedDetails: true);
        var applicationId = await AssertSingleSubmissionAsync(connectionString);
        var options = new DbContextOptionsBuilder<MortgageDbContext>().UseSqlServer(connectionString).Options;
        await using var database = new MortgageDbContext(options);
        var record = await database.Applications.SingleAsync(item => item.Id == applicationId, TestContext.Current.CancellationToken);
        var snapshot = System.Text.Json.JsonSerializer.Deserialize<MortgageApplicationSnapshot>(record.SnapshotJson,
            new System.Text.Json.JsonSerializerOptions(System.Text.Json.JsonSerializerDefaults.Web));
        Assert.NotNull(snapshot);
        var correction = Assert.Single(snapshot.Corrections);
        Assert.Equal(80_000, correction.Before.AnnualIncome);
        Assert.Equal(90_000, correction.After.AnnualIncome);
        Assert.Equal("Corrected after customer contact", correction.Reason);
        Assert.False(snapshot.FinancialReviewRequired);
        Assert.NotNull(snapshot.FinancialReview?.ConfirmedAtUtc);
        Assert.Contains(await database.AuditEntries.Where(entry => entry.ApplicationId == applicationId)
            .ToListAsync(TestContext.Current.CancellationToken), entry => entry.Action.Contains("annual income", StringComparison.Ordinal));
    }

    private static async Task<Guid> AssertSingleSubmissionAsync(string connectionString)
    {
        var options = new DbContextOptionsBuilder<MortgageDbContext>().UseSqlServer(connectionString).Options;
        await using var database = new MortgageDbContext(options);
        var application = Assert.Single(await database.Applications.ToListAsync(TestContext.Current.CancellationToken));
        Assert.Equal(ApplicationStatus.Submitted, application.Status);
        var outbox = Assert.Single(await database.SubmissionOutbox.ToListAsync(TestContext.Current.CancellationToken));
        Assert.Equal(application.Id, outbox.ApplicationId);
        var audit = Assert.Single(await database.AuditEntries.Where(entry => entry.Action == "Application submitted")
            .ToListAsync(TestContext.Current.CancellationToken));
        Assert.Equal(application.Id, audit.ApplicationId);
        return application.Id;
    }

    [Theory]
    [Trait("Category", "SqlBrowser")]
    [InlineData("Server=sql.example.invalid,1433;Database=mortgage_browser_test_0123456789abcdef0123456789abcdef")]
    [InlineData("Server=127.0.0.1,1433;Database=master")]
    public async Task SqlBrowserJourneyRejectsUnsafeDatabases(string connectionString)
    {
        Assert.Throws<InvalidOperationException>(() => SimulatedJourneyEnvironment.CreateIsolatedSqlConnection(connectionString));
        await Assert.ThrowsAsync<InvalidOperationException>(async () =>
        {
            await using var environment = await SimulatedJourneyEnvironment.StartAsync(connectionString);
        });
    }

    private sealed record JourneyResult(string Reference, string DocumentName, string DocumentPath);

    private static async Task<JourneyResult> RunJourneyAsync(
        Uri customerUrl, Uri staffUrl, bool headless, Func<Task>? afterLostSubmission = null,
        bool correctSubmittedDetails = false)
    {
        var suffix = Guid.NewGuid().ToString("N")[..12];
        var documentName = $"fictional-income-{suffix}.pdf";

        await using var customerBrowser = await BrowserSession.StartAsync(headless: headless, ignoreHttpsErrors: headless);
        var customer = customerBrowser.Page;
        await customer.GotoAsync(customerUrl.AbsoluteUri);
        await customer.GetByRole(AriaRole.Button, new() { Name = "Get started" }).ClickAsync();
        await Assertions.Expect(customer.GetByRole(AriaRole.Heading, new() { Name = "Tell us about your plans" })).ToBeVisibleAsync();
        await customer.GetByLabel("Property value").FillAsync("300000");
        await customer.GetByLabel("Your deposit").FillAsync("60000");
        await ContinueAsync(customer);

        await customer.GetByLabel("First name").FillAsync("Fictional");
        await customer.GetByLabel("Last name").FillAsync("BrowserTest");
        await customer.GetByLabel("Email address").FillAsync($"browser-{suffix}@example.invalid");
        await customer.GetByLabel("Mobile number").FillAsync("07700900001");
        await ContinueAsync(customer);

        await customer.GetByLabel("Annual household income").FillAsync("80000");
        await customer.GetByLabel("Monthly credit commitments").FillAsync("250");
        await customer.GetByLabel("Employment status").SelectOptionAsync(new SelectOptionValue { Label = "Employed" });
        await ContinueAsync(customer);
        await Assertions.Expect(customer.GetByRole(AriaRole.Heading, new() { Name = "Choose how you’d like us to check your details" })).ToBeVisibleAsync();
        await ContinueAsync(customer);

        var mortgagesButton = customer.GetByRole(AriaRole.Button, new() { Name = "Continue to mortgages" });
        await Assertions.Expect(mortgagesButton).ToBeEnabledAsync(new() { Timeout = 90_000 });
        await mortgagesButton.ClickAsync();
        await customer.Locator("input[name='SelectedProductId']").First.CheckAsync();
        await ContinueAsync(customer);
        await Assertions.Expect(customer.GetByRole(AriaRole.Heading, new() { Name = "Your mortgage choice is ready" })).ToBeVisibleAsync();

        if (!headless)
            Console.WriteLine("Sign in to the customer test account in the browser, including MFA if prompted.");
        var signInResponse = await customer.RunAndWaitForResponseAsync(
            () => customer.GetByRole(AriaRole.Button, new() { Name = "Sign in or create an account" }).ClickAsync(),
            response => response.Request.Method == "POST" && new Uri(response.Url).AbsolutePath == "/account/login-and-save");
        Assert.True(signInResponse.Status == 302,
            $"Customer sign-in could not start (HTTP {signInResponse.Status}). Check the customer app logs and local identity configuration.");
        await Assertions.Expect(customer.GetByRole(AriaRole.Heading, new() { Name = "Review your application" }))
            .ToBeVisibleAsync(new() { Timeout = headless ? 30_000 : 600_000 });
        if (headless)
        {
            await Assertions.Expect(customer.GetByText("Signed in as Fictional test user", new() { Exact = true })).ToBeVisibleAsync();
            await customer.SetViewportSizeAsync(320, 812);
            await Assertions.Expect(customer.GetByText("Signed in as Fictional test user", new() { Exact = true })).ToBeVisibleAsync();
            await Assertions.Expect(customer.GetByRole(AriaRole.Button, new() { Name = "Sign out" })).ToBeVisibleAsync();
            Assert.True(await customer.Locator(".header-inner").EvaluateAsync<bool>("element => element.scrollWidth <= element.clientWidth"));
            await customer.SetViewportSizeAsync(1280, 720);
        }
        if (afterLostSubmission is not null)
            Console.WriteLine("The following simulated submission response loss warning is expected.");
        await customer.GetByRole(AriaRole.Button, new() { Name = "Submit application" }).ClickAsync();
        if (afterLostSubmission is not null)
        {
            await Assertions.Expect(customer.GetByRole(AriaRole.Heading, new() { Name = "We could not confirm your submission" }))
                .ToBeVisibleAsync();
            await Assertions.Expect(customer.GetByText("Your application may already have been submitted.", new() { Exact = false }))
                .ToBeVisibleAsync();
            await afterLostSubmission();
            await customer.GetByRole(AriaRole.Button, new() { Name = "Retry submission" }).ClickAsync();
        }
        await Assertions.Expect(customer.GetByRole(AriaRole.Heading, new() { Name = "Your application has been submitted" })).ToBeVisibleAsync();

        var receiptText = await customer.Locator("p").Filter(new() { HasText = "Reference:" }).InnerTextAsync();
        var match = System.Text.RegularExpressions.Regex.Match(receiptText, @"M-[0-9A-HJKMNP-TV-Z]{5}(?:-[0-9A-HJKMNP-TV-Z]{5}){3}-[0-9A-HJKMNP-TV-Z]{6}");
        Assert.True(match.Success, "The submission receipt did not contain a valid application reference.");
        var reference = match.Value;
        Console.WriteLine($"Fictional local test application: {reference}");

        await customer.GetByRole(AriaRole.Link, new() { Name = "View your applications" }).ClickAsync();
        var application = customer.Locator("li").Filter(new() { HasText = reference });
        await application.GetByRole(AriaRole.Button, new() { Name = "Open" }).ClickAsync();
        await Assertions.Expect(customer.GetByRole(AriaRole.Heading, new() { Name = "Add any supporting documents" })).ToBeVisibleAsync();

        byte[] pdf;
        await using (var pdfBrowser = await BrowserSession.StartAsync())
        {
            await pdfBrowser.Page.SetContentAsync("<h1>FICTIONAL TEST DOCUMENT</h1><p>Example income: 5000 per month. Not a real document.</p>");
            pdf = await pdfBrowser.Page.PdfAsync();
        }
        await customer.GetByLabel("Choose a file").SetInputFilesAsync(new FilePayload
        {
            Name = documentName,
            MimeType = "application/pdf",
            Buffer = pdf
        });
        await customer.GetByRole(AriaRole.Button, new() { Name = "Upload document" }).ClickAsync();
        var customerDownload = customer.GetByRole(AriaRole.Link, new() { Name = $"Download {documentName}", Exact = true });
        await AssertDownloadAsync(customer, customerDownload, documentName, pdf);
        var documentPath = await customerDownload.GetAttributeAsync("href");
        Assert.NotNull(documentPath);
        Assert.StartsWith("/application/documents/", documentPath);

        await using var staffBrowser = await BrowserSession.StartAsync(headless: headless, ignoreHttpsErrors: headless);
        var staff = staffBrowser.Page;
        if (!headless)
            Console.WriteLine("Sign in to the staff test account in the new browser window, including MFA if prompted.");
        await staff.GotoAsync(staffUrl.AbsoluteUri);
        await Assertions.Expect(staff.GetByRole(AriaRole.Heading, new() { Name = "Mortgage applications" }))
            .ToBeVisibleAsync(new() { Timeout = headless ? 30_000 : 600_000 });
        await staff.GetByLabel("Search by applicant, email, reference or creator ID").FillAsync(reference);
        await staff.GetByRole(AriaRole.Button, new() { Name = "Search", Exact = true }).ClickAsync();
        var row = staff.GetByRole(AriaRole.Row).Filter(new() { HasText = reference });
        await Assertions.Expect(row).ToContainTextAsync("1 uploaded; 1 not verified");
        await row.GetByRole(AriaRole.Link, new() { Name = "Review documents" }).ClickAsync();

        var document = staff.Locator("article.staff-document-card").Filter(new() { HasText = documentName });
        await AssertDownloadAsync(staff, document.GetByRole(AriaRole.Link, new() { Name = "View document" }),
            documentName, pdf);
        await document.GetByLabel("Assigned type").SelectOptionAsync("ProofOfIncome");
        await document.GetByRole(AriaRole.Button, new() { Name = "Change type" }).ClickAsync();
        await document.GetByLabel("Gross pay").FillAsync("5000");
        await document.GetByLabel("Pay period").FillAsync("Monthly");
        await document.GetByRole(AriaRole.Button, new() { Name = "Save values" }).ClickAsync();
        await document.GetByRole(AriaRole.Button, new() { Name = "Mark verified" }).ClickAsync();
        await Assertions.Expect(document.Locator("p").Filter(new() { HasText = "Verification:" })).ToContainTextAsync("Verified by");

        await customer.ReloadAsync();
        await Assertions.Expect(customer.GetByText("Proof of income: Reviewed and verified", new() { Exact = true }))
            .ToBeVisibleAsync();
        if (correctSubmittedDetails)
        {
            await staff.GetByRole(AriaRole.Link, new() { Name = "Back to application" }).ClickAsync();
            await staff.GetByRole(AriaRole.Link, new() { Name = "Correct submitted details" }).ClickAsync();
            await staff.GetByLabel("Phone number").FillAsync("07700900002");
            await staff.GetByLabel("Annual household income").FillAsync("90000");
            await staff.GetByLabel("Reason for correction").FillAsync("Corrected after customer contact");
            await staff.GetByRole(AriaRole.Button, new() { Name = "Save correction" }).ClickAsync();
            await Assertions.Expect(staff.GetByText("Financial details changed.", new() { Exact = false })).ToBeVisibleAsync();
            await Assertions.Expect(staff.GetByText("Reason: Corrected after customer contact", new() { Exact = true })).ToBeVisibleAsync();
            await customer.ReloadAsync();
            await Assertions.Expect(customer.GetByText("The updated financial details are awaiting review.")).ToBeVisibleAsync();
            await Assertions.Expect(customer.GetByText("07700900002", new() { Exact = true })).ToBeVisibleAsync();
            await staff.GetByRole(AriaRole.Button, new() { Name = "Run fresh assessment and product check" }).ClickAsync();
            await Assertions.Expect(staff.GetByRole(AriaRole.Button, new() { Name = "Confirm I reviewed this result" }))
                .ToBeVisibleAsync(new() { Timeout = 90_000 });
            await staff.GetByRole(AriaRole.Button, new() { Name = "Confirm I reviewed this result" }).ClickAsync();
            await Assertions.Expect(staff.GetByText("Financial correction review confirmed.", new() { Exact = true })).ToBeVisibleAsync();
            await customer.ReloadAsync();
            await Assertions.Expect(customer.GetByText("The updated financial details are awaiting review.")).ToHaveCountAsync(0);
            await Assertions.Expect(customer.GetByText("Our team corrected your application details", new() { Exact = false })).ToBeVisibleAsync();
        }
        return new JourneyResult(reference, documentName, documentPath);
    }

    private static async Task VerifyOtherCustomerCannotOpenOrDownloadAsync(
        Uri customerUrl, Guid applicationId, JourneyResult journey)
    {
        await using var browser = await BrowserSession.StartAsync(ignoreHttpsErrors: true);
        var other = browser.Page;
        await other.Context.SetExtraHTTPHeadersAsync(new Dictionary<string, string>
        {
            [SimulatedJourneyEnvironment.OtherCustomerHeader] = "true"
        });
        await other.GotoAsync(new Uri(customerUrl, "/account/login").AbsoluteUri);
        await Assertions.Expect(other.GetByRole(AriaRole.Heading, new() { Name = "Your applications" })).ToBeVisibleAsync();
        await Assertions.Expect(other.GetByText("You do not have any saved applications yet.")).ToBeVisibleAsync();

        await other.GotoAsync(customerUrl.AbsoluteUri);
        await other.GetByRole(AriaRole.Button, new() { Name = "Get started" }).ClickAsync();
        await Assertions.Expect(other.GetByRole(AriaRole.Heading, new() { Name = "Tell us about your plans" })).ToBeVisibleAsync();
        await other.GotoAsync(new Uri(customerUrl, "/account/applications").AbsoluteUri);
        await Assertions.Expect(other.GetByText(journey.Reference)).ToHaveCountAsync(0);
        var ownForm = other.Locator("li form");
        await Assertions.Expect(ownForm).ToHaveCountAsync(1);
        var ownAction = await ownForm.GetAttributeAsync("action");
        var token = await ownForm.Locator("input[name='__RequestVerificationToken']").GetAttributeAsync("value");
        Assert.NotNull(ownAction);
        Assert.NotNull(token);
        Assert.StartsWith("/account/open/", ownAction);
        var form = other.APIRequest.CreateFormData();
        form.Set("__RequestVerificationToken", token);

        var ownOpen = await other.APIRequest.PostAsync(new Uri(customerUrl, ownAction).AbsoluteUri,
            new() { Form = form, MaxRedirects = 0 });
        Assert.Equal(302, ownOpen.Status);
        Assert.EndsWith("/application/resume", ownOpen.Headers["location"]);
        var otherOpen = await other.APIRequest.PostAsync(new Uri(customerUrl, $"/account/open/{applicationId:D}").AbsoluteUri,
            new() { Form = form, MaxRedirects = 0 });
        Assert.Equal(404, otherOpen.Status);
        var otherDownload = await other.APIRequest.GetAsync(new Uri(customerUrl, journey.DocumentPath).AbsoluteUri,
            new() { MaxRedirects = 0 });
        Assert.Equal(404, otherDownload.Status);
    }

    private static async Task ContinueAsync(IPage page) =>
        await page.GetByRole(AriaRole.Button, new() { Name = "Continue", Exact = true }).ClickAsync();

    private static async Task AssertDownloadAsync(IPage page, ILocator link, string fileName, byte[] expected)
    {
        var download = await page.RunAndWaitForDownloadAsync(() => link.ClickAsync());
        Assert.Equal(fileName, download.SuggestedFilename);
        await using var stream = await download.CreateReadStreamAsync();
        using var contents = new MemoryStream();
        await stream.CopyToAsync(contents);
        Assert.Equal(expected, contents.ToArray());
    }

    private static Uri LocalOrigin(string variableName, int expectedPort)
    {
        var uri = E2EConfiguration.GetBaseUri(variableName);
        if (uri.Scheme != Uri.UriSchemeHttps ||
            !uri.Host.Equals("localhost", StringComparison.OrdinalIgnoreCase) ||
            uri.Port != expectedPort)
        {
            throw new InvalidOperationException($"{variableName} must be https://localhost:{expectedPort} for this data-creating test.");
        }

        return uri;
    }
}
