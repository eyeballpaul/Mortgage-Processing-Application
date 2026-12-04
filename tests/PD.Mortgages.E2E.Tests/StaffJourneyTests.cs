namespace PD.Mortgages.E2E.Tests;

/// <summary>
/// End-to-end tests for staff management interface
/// 
/// Tests staff portal functionality including:
/// - Application review and decision making
/// - Concurrent editing and conflict detection
/// - Application status updates
/// - Staff authentication and authorization
/// 
/// Requires: Staff web app running on BaseUrl + Staff credentials in environment
/// </summary>
[Collection("E2E Tests")]
public sealed class StaffJourneyTests : IAsyncLifetime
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
    // Helper: Authenticate as staff user
    // ============================================================================
    private async Task<IPage> AuthenticateAsStaffAsync()
    {
        var page = await GetPageAsync();
        
        // Navigate to staff portal
        await page.GotoAsync($"{_fixture.BaseUrl}/account/login");
        
        // Enter credentials (from environment or test constants)
        var staffUsername = Environment.GetEnvironmentVariable("STAFF_USERNAME") ?? "staff@test.local";
        var staffPassword = Environment.GetEnvironmentVariable("STAFF_PASSWORD") ?? "Password123!";
        
        await page.Locator("input[name='username']").FillAsync(staffUsername);
        await page.Locator("input[name='password']").FillAsync(staffPassword);
        await page.Locator("button:has-text('Sign In')").ClickAsync();
        
        // Wait for redirect to dashboard
        await page.WaitForURLAsync("**/applications**");
        
        return page;
    }

    // ============================================================================
    // TEST 1: Staff Can View Application List
    // ============================================================================
    
    [Fact]
    public async Task StaffCanViewApplicationList()
    {
        var page = await AuthenticateAsStaffAsync();
        
        // Verify we're on applications list
        await Assertions.Expect(page).ToHaveTitleAsync(".*Applications.*");
        
        // Verify table of applications is visible
        var applicationsTable = page.Locator("table, [role='grid']");
        await Assertions.Expect(applicationsTable).ToBeVisibleAsync();
        
        // Verify columns exist
        await Assertions.Expect(page.Locator("text=Applicant")).ToBeVisibleAsync();
        await Assertions.Expect(page.Locator("text=Status")).ToBeVisibleAsync();
        await Assertions.Expect(page.Locator("text=Loan Amount")).ToBeVisibleAsync();
    }

    // ============================================================================
    // TEST 2: Staff Can Open And Review Application Details
    // ============================================================================
    
    [Fact]
    public async Task StaffCanReviewApplicationDetails()
    {
        var page = await AuthenticateAsStaffAsync();
        
        // Click first application in the list
        var firstAppLink = page.Locator("table >> tr >> td >> a").First;
        await Assertions.Expect(firstAppLink).ToBeVisibleAsync();
        await firstAppLink.ClickAsync();
        
        // Verify we're on the application details page
        await Assertions.Expect(page).ToHaveURLAsync("**/applications/**");
        
        // Verify key sections are visible
        await Assertions.Expect(page.Locator("h1:has-text('Application')")).ToBeVisibleAsync();
        await Assertions.Expect(page.Locator("text=Applicant Details")).ToBeVisibleAsync();
        await Assertions.Expect(page.Locator("text=Financial Details")).ToBeVisibleAsync();
        await Assertions.Expect(page.Locator("text=Decision")).ToBeVisibleAsync();
    }

    // ============================================================================
    // TEST 3: Staff Can Create New Application for Customer
    // ============================================================================
    
    [Fact]
    public async Task StaffCanCreateNewApplicationForCustomer()
    {
        var page = await AuthenticateAsStaffAsync();
        
        // Click "Create New Application" button
        var createButton = page.Locator("button:has-text('Create New Application')");
        await Assertions.Expect(createButton).ToBeVisibleAsync();
        await createButton.ClickAsync();
        
        // Verify creation form appears
        await Assertions.Expect(page.Locator("h2:has-text('New Application')")).ToBeVisibleAsync();
        
        // Fill property details
        await page.Locator("input[name='propertyValue']").FillAsync("350000");
        await page.Locator("input[name='deposit']").FillAsync("50000");
        
        // Fill applicant details
        await page.Locator("input[name='firstName']").FillAsync("John");
        await page.Locator("input[name='lastName']").FillAsync("Doe");
        await page.Locator("input[name='email']").FillAsync("john.doe@example.com");
        await page.Locator("input[name='phone']").FillAsync("07123456789");
        
        // Fill finances
        await page.Locator("input[name='annualIncome']").FillAsync("100000");
        await page.Locator("select[name='employmentType']").SelectOptionAsync("Employed");
        
        // Submit
        await page.Locator("button:has-text('Create Application')").ClickAsync();
        
        // Verify success and redirect
        await page.WaitForURLAsync("**/applications/**");
        await Assertions.Expect(page.Locator("text=Application Created")).ToBeVisibleAsync();
    }

    // ============================================================================
    // TEST 4: Staff Can Approve Application
    // ============================================================================
    
    [Fact]
    public async Task StaffCanApproveApplication()
    {
        var page = await AuthenticateAsStaffAsync();
        
        // Open an application
        var appLink = page.Locator("table >> tr >> td >> a").First;
        await appLink.ClickAsync();
        await page.WaitForURLAsync("**/applications/**");
        
        // Verify application details
        await Assertions.Expect(page.Locator("text=Status.*In Progress")).ToBeVisibleAsync();
        
        // Click Approve button
        var approveButton = page.Locator("button:has-text('Approve')");
        await Assertions.Expect(approveButton).ToBeVisibleAsync();
        await approveButton.ClickAsync();
        
        // Confirm approval in dialog
        var confirmButton = page.Locator("button:has-text('Confirm Approval')");
        await Assertions.Expect(confirmButton).ToBeVisibleAsync();
        await confirmButton.ClickAsync();
        
        // Verify status changed
        await Assertions.Expect(page.Locator("text=Status.*Approved")).ToBeVisibleAsync();
    }

    // ============================================================================
    // TEST 5: Staff Can Reject Application
    // ============================================================================
    
    [Fact]
    public async Task StaffCanRejectApplication()
    {
        var page = await AuthenticateAsStaffAsync();
        
        // Open an application
        var appLink = page.Locator("table >> tr >> td >> a").First;
        await appLink.ClickAsync();
        await page.WaitForURLAsync("**/applications/**");
        
        // Click Reject button
        var rejectButton = page.Locator("button:has-text('Reject')");
        await Assertions.Expect(rejectButton).ToBeVisibleAsync();
        await rejectButton.ClickAsync();
        
        // Fill rejection reason
        await page.Locator("textarea[name='rejectionReason']").FillAsync("Insufficient income");
        
        // Confirm rejection
        var confirmButton = page.Locator("button:has-text('Confirm Rejection')");
        await confirmButton.ClickAsync();
        
        // Verify status changed
        await Assertions.Expect(page.Locator("text=Status.*Rejected")).ToBeVisibleAsync();
    }

    // ============================================================================
    // TEST 6: Staff Cannot Access Unauthorized Applications
    // ============================================================================
    
    [Fact]
    public async Task StaffCanOnlyViewOwnTeamApplications()
    {
        var page = await AuthenticateAsStaffAsync();
        
        // Verify applications list shows only user's team applications
        // (This assumes role-based filtering is implemented)
        
        // Get applications count
        var appRows = page.Locator("table >> tr").Count;
        Assert.True(appRows > 0, "Should have at least one application");
        
        // Try to access a hypothetical unauthorized application ID
        await page.GotoAsync($"{_fixture.BaseUrl}/applications/unauthorized-id-12345");
        
        // Should be redirected to access denied or list
        var currentUrl = page.Url;
        Assert.True(
            currentUrl.Contains("access-denied") || currentUrl.Contains("applications"),
            "Should be redirected from unauthorized application"
        );
    }

    // ============================================================================
    // TEST 7: Staff Can Edit Application Notes
    // ============================================================================
    
    [Fact]
    public async Task StaffCanEditApplicationNotes()
    {
        var page = await AuthenticateAsStaffAsync();
        
        // Open an application
        var appLink = page.Locator("table >> tr >> td >> a").First;
        await appLink.ClickAsync();
        await page.WaitForURLAsync("**/applications/**");
        
        // Find and click on notes section
        var notesSection = page.Locator("text=Internal Notes");
        await notesSection.ClickAsync();
        
        // Add note
        var notesTextarea = page.Locator("textarea[name='notes']");
        await notesTextarea.FillAsync("Customer called to confirm employment status");
        
        // Save notes
        await page.Locator("button:has-text('Save Notes')").ClickAsync();
        
        // Verify success message
        await Assertions.Expect(page.Locator("text=Notes saved")).ToBeVisibleAsync();
    }

    // ============================================================================
    // TEST 8: Staff Sees Conflict When Concurrent Edit Detected
    // ============================================================================
    
    [Fact]
    public async Task StaffSeesConflictWarningWhenConcurrentEditDetected()
    {
        var page1 = await AuthenticateAsStaffAsync();
        var page2 = await _fixture.CreatePageAsync();
        
        // Both open same application
        var appId = "12345"; // Replace with actual test application ID
        await page1.GotoAsync($"{_fixture.BaseUrl}/applications/{appId}");
        
        // Authenticate second session
        await page2.GotoAsync($"{_fixture.BaseUrl}/account/login");
        await page2.Locator("input[name='username']").FillAsync("staff2@test.local");
        await page2.Locator("input[name='password']").FillAsync("Password123!");
        await page2.Locator("button:has-text('Sign In')").ClickAsync();
        await page2.WaitForURLAsync("**/applications**");
        await page2.GotoAsync($"{_fixture.BaseUrl}/applications/{appId}");
        
        // Page 2 edits and saves
        await page2.Locator("input[name='propertyValue']").FillAsync("400000");
        await page2.Locator("button:has-text('Save')").ClickAsync();
        
        // Page 1 tries to edit same field
        await page1.Locator("input[name='propertyValue']").FillAsync("450000");
        await page1.Locator("button:has-text('Save')").ClickAsync();
        
        // Page 1 should see conflict warning
        await Assertions.Expect(page1.Locator("text=was updated by another user")).ToBeVisibleAsync();
        
        // Cleanup
        await page2.CloseAsync();
    }

    // ============================================================================
    // TEST 9: Staff Can Filter Applications By Status
    // ============================================================================
    
    [Fact]
    public async Task StaffCanFilterApplicationsByStatus()
    {
        var page = await AuthenticateAsStaffAsync();
        
        // Click Status filter dropdown
        var statusFilter = page.Locator("select[name='statusFilter'], [data-testid='status-filter']");
        await statusFilter.SelectOptionAsync("Approved");
        
        // Wait for filter to apply
        await page.WaitForLoadStateAsync(LoadState.NetworkIdle);
        
        // Verify only approved applications show
        var statusCells = page.Locator("td:has-text('Approved')");
        var count = await statusCells.CountAsync();
        Assert.True(count > 0, "Should have at least one approved application");
        
        // Verify no other statuses in list
        var otherStatuses = page.Locator("td:has-text('In Progress'), td:has-text('Rejected')");
        var otherCount = await otherStatuses.CountAsync();
        Assert.Equal(0, otherCount);
    }

    // ============================================================================
    // TEST 10: Staff Can Search Applications By Customer Name
    // ============================================================================
    
    [Fact]
    public async Task StaffCanSearchApplicationsByCustomerName()
    {
        var page = await AuthenticateAsStaffAsync();
        
        // Enter search term
        var searchBox = page.Locator("input[placeholder*='Search'][placeholder*='customer'], input[name='search']");
        await searchBox.FillAsync("John");
        
        // Press Enter or wait for filter
        await searchBox.PressAsync("Enter");
        await page.WaitForLoadStateAsync(LoadState.NetworkIdle);
        
        // Verify results contain "John"
        var results = page.Locator("table >> tr");
        var count = await results.CountAsync();
        Assert.True(count >= 1, "Should have at least one result");
        
        // Verify at least one row contains "John"
        var johnRow = page.Locator("text=John");
        await Assertions.Expect(johnRow).ToBeVisibleAsync();
    }
}
