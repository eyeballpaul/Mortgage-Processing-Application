namespace PD.Mortgages.E2E.Tests;

/// <summary>
/// End-to-end tests for customer application journey
/// 
/// Tests the complete flow from application start through submission,
/// including validation, session persistence, and error handling.
/// 
/// Requires: Customer web app running on BaseUrl
/// Setup: dotnet test -- --playwright-browser=chromium
/// </summary>
[Collection("E2E Tests")]
public sealed class CustomerJourneyTests : IAsyncLifetime
{
    private readonly PlaywrightFixture _fixture = new();
    private IPage? _page;

    public async Task InitializeAsync() => await _fixture.InitializeAsync();
    public async Task DisposeAsync()
    {
        if (_page != null)
            await _page.CloseAsync();
        await _fixture.DisposeAsync();
    }

    private async Task<IPage> GetPageAsync()
    {
        if (_page == null)
            _page = await _fixture.CreatePageAsync();
        return _page;
    }

    // ============================================================================
    // TEST 1: Customer Can Start New Application
    // ============================================================================
    // Verifies customer can navigate to the app start page and initiate application
    
    [Fact]
    public async Task CustomerCanStartNewApplication()
    {
        var page = await GetPageAsync();
        
        // Navigate to customer portal
        await page.GotoAsync($"{_fixture.BaseUrl}/applications");
        
        // Verify we're on the applications page
        await Assertions.Expect(page).ToHaveTitleAsync(".*Application.*");
        
        // Click "Start New Application" button
        var startButton = page.Locator("button:has-text('Start New Application')");
        await Assertions.Expect(startButton).ToBeVisibleAsync();
        await startButton.ClickAsync();
        
        // Verify we're now on the first step (Qualification)
        await Assertions.Expect(page).ToHaveURLAsync("**/wizard/**");
        await Assertions.Expect(page.Locator("h1:has-text('Property Details')")).ToBeVisibleAsync();
    }

    // ============================================================================
    // TEST 2: Customer Can Enter Qualification Details  
    // ============================================================================
    // Tests property value and deposit entry with LTV calculation
    
    [Fact]
    public async Task CustomerCanEnterQualificationDetails()
    {
        var page = await GetPageAsync();
        await page.GotoAsync($"{_fixture.BaseUrl}/applications");
        
        // Start application
        await page.Locator("button:has-text('Start New Application')").ClickAsync();
        await page.WaitForURLAsync("**/wizard/**");
        
        // Enter property value
        var propertyValueInput = page.Locator("input[name='propertyValue']");
        await propertyValueInput.FillAsync("350000");
        
        // Enter deposit
        var depositInput = page.Locator("input[name='deposit']");
        await depositInput.FillAsync("50000");
        
        // Verify LTV is calculated (350000 - 50000 = 300000 loan / 350000 property = 85.7% LTV)
        var ltvDisplay = page.Locator("text=85.*%");
        await Assertions.Expect(ltvDisplay).ToBeVisibleAsync();
        
        // Click Next
        await page.Locator("button:has-text('Next')").ClickAsync();
        
        // Verify we moved to Finances step
        await Assertions.Expect(page.Locator("h1:has-text('Financial Details')")).ToBeVisibleAsync();
    }

    // ============================================================================
    // TEST 3: Customer Cannot Proceed With Invalid Qualification
    // ============================================================================
    // Validates client-side and server-side validation
    
    [Theory]
    [InlineData("", "50000", "required")]
    [InlineData("350000", "", "required")]
    [InlineData("49999", "10000", "50,000")]
    [InlineData("5000001", "10000", "5,000,000")]
    [InlineData("100000", "100000", "100% or more")]
    public async Task CustomerCannotProceedWithInvalidQualification(string propertyValue, string deposit, string expectedError)
    {
        var page = await GetPageAsync();
        await page.GotoAsync($"{_fixture.BaseUrl}/applications");
        await page.Locator("button:has-text('Start New Application')").ClickAsync();
        await page.WaitForURLAsync("**/wizard/**");
        
        // Try to fill with invalid values
        if (!string.IsNullOrEmpty(propertyValue))
            await page.Locator("input[name='propertyValue']").FillAsync(propertyValue);
        
        if (!string.IsNullOrEmpty(deposit))
            await page.Locator("input[name='deposit']").FillAsync(deposit);
        
        // Try to proceed
        var nextButton = page.Locator("button:has-text('Next')");
        await nextButton.ClickAsync();
        
        // Verify error message appears
        var errorLocator = page.Locator($"text={expectedError}");
        await Assertions.Expect(errorLocator).ToBeVisibleAsync();
        
        // Verify we're still on qualification step
        await Assertions.Expect(page.Locator("h1:has-text('Property Details')")).ToBeVisibleAsync();
    }

    // ============================================================================
    // TEST 4: Customer Can Complete Full Application Journey
    // ============================================================================
    // End-to-end flow: Qualification → Finances → Consents → Decision → Submit
    
    [Fact]
    public async Task CustomerCanCompleteFullApplicationJourney()
    {
        var page = await GetPageAsync();
        await page.GotoAsync($"{_fixture.BaseUrl}/applications");
        
        // ─── STEP 1: Qualification ─────────────────────────────────────────
        await page.Locator("button:has-text('Start New Application')").ClickAsync();
        await page.WaitForURLAsync("**/wizard/**");
        
        await page.Locator("input[name='propertyValue']").FillAsync("350000");
        await page.Locator("input[name='deposit']").FillAsync("50000");
        await page.Locator("button:has-text('Next')").ClickAsync();
        
        // Verify Financial Details step
        await Assertions.Expect(page.Locator("h1:has-text('Financial Details')")).ToBeVisibleAsync();
        
        // ─── STEP 2: Finances ──────────────────────────────────────────────
        await page.Locator("input[name='annualIncome']").FillAsync("100000");
        await page.Locator("input[name='monthlyExpenses']").FillAsync("2000");
        
        // Select employment type dropdown
        await page.Locator("select[name='employmentType']").SelectOptionAsync("Employed");
        
        await page.Locator("button:has-text('Next')").ClickAsync();
        
        // Verify Consents step
        await Assertions.Expect(page.Locator("h1:has-text('Consents')")).ToBeVisibleAsync();
        
        // ─── STEP 3: Consents ──────────────────────────────────────────────
        // Accept credit check consent
        await page.Locator("input[type='checkbox'][name='creditCheckConsent']").CheckAsync();
        
        // Accept terms
        await page.Locator("input[type='checkbox'][name='termsAccepted']").CheckAsync();
        
        await page.Locator("button:has-text('Get Decision')").ClickAsync();
        
        // Verify Decision in Principle step
        await Assertions.Expect(page.Locator("h1:has-text('Decision')")).ToBeVisibleAsync();
        
        // ─── STEP 4: Review Decision ─────────────────────────────────────
        // Wait for decision to load
        await page.WaitForSelectorAsync("text=Decision In Principle");
        
        // Verify decision details are shown
        await Assertions.Expect(page.Locator("text=Loan Amount.*300")).ToBeVisibleAsync();
        
        // ─── STEP 5: Submit Application ────────────────────────────────────
        await page.Locator("button:has-text('Submit Application')").ClickAsync();
        
        // Verify success page
        await Assertions.Expect(page.Locator("h1:has-text('Submitted')")).ToBeVisibleAsync();
    }

    // ============================================================================
    // TEST 5: Customer Can Save And Resume Draft
    // ============================================================================
    // Verifies session persistence across navigations
    
    [Fact]
    public async Task CustomerCanSaveAndResumeDraft()
    {
        var page = await GetPageAsync();
        
        // Start application
        await page.GotoAsync($"{_fixture.BaseUrl}/applications");
        await page.Locator("button:has-text('Start New Application')").ClickAsync();
        await page.WaitForURLAsync("**/wizard/**");
        
        // Get application ID from URL
        var url = page.Url;
        var appIdMatch = Regex.Match(url, @"(\w+-\w+-\w+-\w+-\w+)");
        var applicationId = appIdMatch.Groups[1].Value;
        
        // Fill first step
        await page.Locator("input[name='propertyValue']").FillAsync("350000");
        await page.Locator("input[name='deposit']").FillAsync("50000");
        
        // Don't click next - just navigate away
        await page.GotoAsync($"{_fixture.BaseUrl}/applications");
        
        // Resume application from list
        var resumeLink = page.Locator($"a:has-text('{applicationId}')");
        await Assertions.Expect(resumeLink).ToBeVisibleAsync();
        await resumeLink.ClickAsync();
        
        // Verify draft data is restored
        await Assertions.Expect(page.Locator("input[name='propertyValue']"))
            .ToHaveValueAsync("350000");
        await Assertions.Expect(page.Locator("input[name='deposit']"))
            .ToHaveValueAsync("50000");
    }

    // ============================================================================
    // TEST 6: Customer Can Navigate Back And Edit Previous Steps
    // ============================================================================
    
    [Fact]
    public async Task CustomerCanEditPreviousStepsBeforeSubmit()
    {
        var page = await GetPageAsync();
        await page.GotoAsync($"{_fixture.BaseUrl}/applications");
        await page.Locator("button:has-text('Start New Application')").ClickAsync();
        await page.WaitForURLAsync("**/wizard/**");
        
        // Fill qualification
        await page.Locator("input[name='propertyValue']").FillAsync("350000");
        await page.Locator("input[name='deposit']").FillAsync("50000");
        await page.Locator("button:has-text('Next')").ClickAsync();
        
        // Fill finances
        await page.Locator("input[name='annualIncome']").FillAsync("100000");
        await page.Locator("input[name='monthlyExpenses']").FillAsync("2000");
        await page.Locator("select[name='employmentType']").SelectOptionAsync("Employed");
        await page.Locator("button:has-text('Next')").ClickAsync();
        
        // Click back to edit qualification
        await page.Locator("button:has-text('Back')").ClickAsync();
        
        // Verify we're back on finances step
        await Assertions.Expect(page.Locator("h1:has-text('Financial Details')")).ToBeVisibleAsync();
        
        // Click back again
        await page.Locator("button:has-text('Back')").ClickAsync();
        
        // Verify we're back on qualification and data persisted
        await Assertions.Expect(page.Locator("h1:has-text('Property Details')")).ToBeVisibleAsync();
        await Assertions.Expect(page.Locator("input[name='propertyValue']"))
            .ToHaveValueAsync("350000");
        
        // Edit property value
        await page.Locator("input[name='propertyValue']").FillAsync("400000");
        await page.Locator("button:has-text('Next')").ClickAsync();
        
        // Verify finances are still there
        await Assertions.Expect(page.Locator("input[name='annualIncome']"))
            .ToHaveValueAsync("100000");
    }
}
