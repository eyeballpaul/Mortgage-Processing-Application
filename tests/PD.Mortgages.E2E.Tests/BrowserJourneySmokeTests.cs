namespace PD.Mortgages.E2E.Tests;

public sealed class BrowserJourneySmokeTests
{
    [Fact]
    public async Task CustomerHomePageLoads()
    {
        var baseUri = E2EConfiguration.GetBaseUri("E2E_CUSTOMER_BASE_URL");
        await using var browser = await BrowserSession.StartAsync();

        var response = await browser.Page.GotoAsync(new Uri(baseUri, "/").AbsoluteUri);

        Assert.NotNull(response);
        Assert.Equal(200, response.Status);
        await Assertions.Expect(
            browser.Page.GetByRole(AriaRole.Heading, new() { Name = "A mortgage that moves you forward." }))
            .ToBeVisibleAsync();
    }

    [Fact]
    public async Task CustomerSignInRedirectsToExternalIdentity()
    {
        var baseUri = E2EConfiguration.GetBaseUri("E2E_CUSTOMER_BASE_URL");
        await using var browser = await BrowserSession.StartAsync();

        var response = await browser.Page.GotoAsync(new Uri(baseUri, "/account/login").AbsoluteUri);

        Assert.NotNull(response);
        Assert.Equal(200, response.Status);
        var identityUri = new Uri(browser.Page.Url);
        Assert.True(
            identityUri.Host.Equals("ciamlogin.com", StringComparison.OrdinalIgnoreCase) ||
            identityUri.Host.EndsWith(".ciamlogin.com", StringComparison.OrdinalIgnoreCase),
            "Customer sign-in did not reach the configured external identity provider.");
        Assert.True(
            identityUri.Query.Contains("response_type=code", StringComparison.OrdinalIgnoreCase),
            "Customer sign-in did not start the authorization-code flow.");
    }

    [Fact]
    public async Task StaffApplicationsRequireEntraSignIn()
    {
        var baseUri = E2EConfiguration.GetBaseUri("E2E_STAFF_BASE_URL");
        await using var browser = await BrowserSession.StartAsync();

        var response = await browser.Page.GotoAsync(new Uri(baseUri, "/").AbsoluteUri);

        Assert.NotNull(response);
        Assert.Equal(200, response.Status);
        var identityUri = new Uri(browser.Page.Url);
        Assert.True(
            identityUri.Host.Equals("login.microsoftonline.com", StringComparison.OrdinalIgnoreCase) ||
            identityUri.Host.EndsWith(".login.microsoftonline.com", StringComparison.OrdinalIgnoreCase),
            "The staff application did not require Entra sign-in.");
        Assert.True(
            identityUri.Query.Contains("response_type=code", StringComparison.OrdinalIgnoreCase),
            "Staff sign-in did not start the authorization-code flow.");
    }
}
