# Comprehensive Test Infrastructure - Implementation Guide

This document describes all test types created and provides setup/implementation guidance.

## Overview

You now have test infrastructure for:
1. ✅ **E2E Browser Tests** (Playwright) - Implemented
2. ✅ **Performance/Load Tests** (k6) - Implemented  
3. **Security Tests** - Template provided below
4. **API Contract Tests** (Pact) - Template provided below
5. **Smoke Tests** - Template provided below
6. **Database Migration Tests** - Template provided below

---

## 1. E2E BROWSER TESTS (Playwright) ✅ IMPLEMENTED

**Files Created:**
- `tests/PD.Mortgages.E2E.Tests/PD.Mortgages.E2E.Tests.csproj`
- `tests/PD.Mortgages.E2E.Tests/GlobalUsings.cs`
- `tests/PD.Mortgages.E2E.Tests/PlaywrightFixture.cs`
- `tests/PD.Mortgages.E2E.Tests/CustomerJourneyTests.cs` (6 tests)
- `tests/PD.Mortgages.E2E.Tests/StaffJourneyTests.cs` (10 tests)

**Test Coverage:**
- Customer complete journey: Start → Qualification → Finances → Consents → Decision → Submit
- Customer validation: Invalid inputs, error handling
- Customer draft persistence: Save and resume
- Staff authentication and authorization
- Staff application review and approval/rejection
- Staff concurrent editing conflict detection
- Filtering and searching

**Run Tests:**
```bash
# Install Playwright browsers
pwsh bin/Debug/net11.0/playwright.ps1 install

# Run all E2E tests
dotnet test tests/PD.Mortgages.E2E.Tests/PD.Mortgages.E2E.Tests.csproj

# Run specific test
dotnet test tests/PD.Mortgages.E2E.Tests/PD.Mortgages.E2E.Tests.csproj --filter "CustomerCanStartNewApplication"

# Run with debugging (headed browser)
# Edit PlaywrightFixture to: headless = false
```

**Customization Needed:**
1. Update `PlaywrightFixture.cs` BaseUrl to match your app URLs
2. Update `AuthenticateAsStaffAsync()` with real staff credentials
3. Update application IDs and test data as needed

---

## 2. PERFORMANCE/LOAD TESTS (k6) ✅ IMPLEMENTED

**File Created:**
- `tests/performance/warm-mode-load-test.js`

**Test Coverage:**
- Health checks (<10ms)
- Portal page load (<150ms)
- API list endpoints (<100ms)
- API POST operations (<200ms)
- Decision generation (<500ms)
- Eligibility checks (<150ms)
- Error rate tracking

**Performance Thresholds:**
```
p95 latency: <100ms (single replica warm mode)
p99 latency: <200ms
Error rate: <0.1% (1 in 1000)
HTTP failure rate: <1%
```

**Run Tests:**

```bash
# Install k6 (macOS)
brew install k6

# Run warm mode load test
k6 run --vus 20 --duration 300s tests/performance/warm-mode-load-test.js

# With custom URLs
k6 run \
  --env BASE_URL=http://localhost:5000 \
  --env API_URL=http://localhost:5001 \
  --vus 20 \
  --duration 300s \
  tests/performance/warm-mode-load-test.js

# Output results to JSON
k6 run -o json=results.json --vus 20 --duration 300s tests/performance/warm-mode-load-test.js
```

**Create Cold Mode Test:**

Create `tests/performance/cold-mode-load-test.js` by copying warm-mode and updating:
- Change thresholds: `'api_duration': ['p(95)<5000']` (expect 5-15 second cold start)
- Add note: "First request will trigger Azure Container Apps startup"

---

## 3. SECURITY TESTS (C#/xUnit)

Create `tests/PD.Security.Tests/AuthorizationBoundaryTests.cs`:

```csharp
using System;
using System.Collections.Generic;
using System.Net;
using System.Threading.Tasks;
using Microsoft.AspNetCore.Mvc.Testing;
using Xunit;

namespace PD.Mortgages.Security.Tests;

public sealed class AuthorizationBoundaryTests : IAsyncLifetime
{
    private WebApplicationFactory<Program>? _factory;
    private HttpClient? _staffClient;
    private HttpClient? _customerClient;

    public async Task InitializeAsync()
    {
        _factory = new WebApplicationFactory<Program>();
        _staffClient = _factory.CreateClient();
        _customerClient = _factory.CreateClient();
        
        // Authenticate as different roles
        // ... authentication setup
        await Task.CompletedTask;
    }

    public async Task DisposeAsync()
    {
        _staffClient?.Dispose();
        _customerClient?.Dispose();
        _factory?.Dispose();
        await Task.CompletedTask;
    }

    // ============================================================================
    // TEST 1: Staff Cannot Access Customer Data
    // ============================================================================
    [Fact]
    public async Task StaffCannotAccessOtherStaffApplications()
    {
        // User 1 creates application
        var createResponse = await _staffClient.PostAsync("/api/v1/mortgages", ...);
        var appId = "extracted-from-response";

        // User 2 (different staff) tries to access
        var getResponse = await _staffClient.GetAsync($"/api/v1/mortgages/{appId}");
        
        // Should be forbidden or return not found (don't leak existence)
        Assert.True(
            getResponse.StatusCode == HttpStatusCode.Forbidden ||
            getResponse.StatusCode == HttpStatusCode.NotFound
        );
    }

    // ============================================================================
    // TEST 2: Customer Cannot Access Other Customer Data
    // ============================================================================
    [Fact]
    public async Task CustomerCannotAccessOtherCustomerApplications()
    {
        // Customer 1 creates application
        var createResponse = await _customerClient.PostAsync("/api/v1/mortgages", ...);
        
        // Customer 2 tries to guess URL
        var otherCustomerId = Guid.NewGuid();
        var getResponse = await _customerClient.GetAsync($"/api/v1/mortgages/{otherCustomerId}");
        
        Assert.Equal(HttpStatusCode.NotFound, getResponse.StatusCode);
    }

    // ============================================================================
    // TEST 3: SQL Injection Attempts Are Rejected
    // ============================================================================
    [Fact]
    public async Task SqlInjectionAttemptsAreBlocked()
    {
        var payload = new { email = "test' OR '1'='1" };
        var response = await _customerClient.PostAsync(
            "/api/v1/applications/search",
            new StringContent(JsonSerializer.Serialize(payload))
        );

        Assert.NotEqual(HttpStatusCode.OK, response.StatusCode);
    }

    // ============================================================================
    // TEST 4: XSS Attempts Are Sanitized
    // ============================================================================
    [Fact]
    public async Task XssAttemptsAreSanitized()
    {
        var payload = new { notes = "<script>alert('xss')</script>" };
        var response = await _staffClient.PostAsync(
            "/api/v1/applications/1/notes",
            new StringContent(JsonSerializer.Serialize(payload))
        );

        // Should succeed but sanitize content
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        
        var content = await response.Content.ReadAsStringAsync();
        Assert.DoesNotContain("<script>", content);
    }

    // ============================================================================
    // TEST 5: CSRF Token Validation
    // ============================================================================
    [Fact]
    public async Task SubmissionWithoutValidCsrfTokenFails()
    {
        var response = await _staffClient.PostAsync(
            "/applications/1/step/1",
            new FormUrlEncodedContent(new[] {
                new KeyValuePair<string, string>("propertyValue", "350000"),
                // Missing __RequestVerificationToken
            })
        );

        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
    }

    // ============================================================================
    // TEST 6: Rate Limiting Prevents Brute Force
    // ============================================================================
    [Fact]
    public async Task RateLimitingPreventsExcessiveRequests()
    {
        // Make 100+ requests in short succession
        var tasks = new List<Task>();
        for (int i = 0; i < 100; i++)
        {
            tasks.Add(_customerClient.GetAsync("/api/v1/mortgages"));
        }

        await Task.WhenAll(tasks);

        // Last request should be rate limited (429)
        var finalResponse = await _customerClient.GetAsync("/api/v1/mortgages");
        Assert.Equal(HttpStatusCode.TooManyRequests, finalResponse.StatusCode);
    }
}
```

**Create `tests/PD.Security.Tests/SensitiveDataExposureTests.cs`:**

```csharp
// Test that:
// - Passwords are never logged
// - Credit card data never appears in responses
// - Errors don't leak internal structure
// - Timestamps don't reveal processing duration (timing attacks)
```

---

## 4. API CONTRACT TESTS (Pact)

Create `tests/PD.Contract.Tests/MortgageProductsApiPactTests.cs`:

```csharp
using System;
using System.Collections.Generic;
using System.Net.Http;
using System.Threading.Tasks;
using PactNet;
using PactNet.Matchers;
using Xunit;

namespace PD.Mortgages.Contract.Tests;

public sealed class MortgageProductsApiPactTests : IAsyncLifetime
{
    private IPactBuilder? _pactBuilder;
    private string? _productsApiUrl;

    public async Task InitializeAsync()
    {
        _productsApiUrl = "http://127.0.0.1:9001";
        _pactBuilder = new PactBuilder().ServiceConsumer("MortgageApi")
            .HasPactWith("ProductsApi")
            .MockServerPort(9001);

        await Task.CompletedTask;
    }

    public async Task DisposeAsync()
    {
        if (_pactBuilder != null)
        {
            _pactBuilder.VerifyAndWritePactFiles();
        }
        await Task.CompletedTask;
    }

    // ============================================================================
    // TEST 1: Mortgage API Gets Product List
    // ============================================================================
    [Fact]
    public async Task MortgageApiCanGetProductList()
    {
        // Define expected interaction
        _pactBuilder!
            .UponReceiving("a request for available products")
            .Given("products exist")
            .WithRequest(HttpMethod.Get, "/api/v1/products")
            .AndQueryParameter("loanAmount", "300000")
            .AndQueryParameter("propertyValue", "350000")
            .WillRespondWith(200)
            .WithHeader("Content-Type", "application/json")
            .WithJsonBody(Match.JsonArray(Match.JsonObject()
                .WithProperty("id", Match.Type<string>())
                .WithProperty("name", "Fixed 4.5%")
                .WithProperty("rate", 4.5M)
                .WithProperty("term", 25)
            ));

        await _pactBuilder.ExecuteTestAsync(async () =>
        {
            var client = new HttpClient { BaseAddress = new Uri(_productsApiUrl!) };
            var response = await client.GetAsync("/api/v1/products?loanAmount=300000&propertyValue=350000");
            
            Assert.True(response.IsSuccessStatusCode);
        });
    }

    // ============================================================================
    // TEST 2: Product Response Structure Is Stable
    // ============================================================================
    [Fact]
    public async Task ProductResponseContainsRequiredFields()
    {
        // This test verifies that if Products API changes response format,
        // Mortgage API tests fail immediately (before production)
        
        var expectedStructure = new
        {
            id = default(string),
            name = default(string),
            rate = default(decimal),
            term = default(int),
            features = new[] { "" },
        };

        // Verify contract
        // ...
    }
}
```

---

## 5. SMOKE TESTS (Post-Deployment)

Create `tests/PD.Smoke.Tests/DeploymentSmokeTests.cs`:

```csharp
namespace PD.Mortgages.Smoke.Tests;

[CollectionDefinition("Smoke Tests", DisableParallelization = true)]
public class SmokeTestCollection
{
}

[Collection("Smoke Tests")]
public sealed class DeploymentSmokeTests
{
    private readonly string _baseUrl = Environment.GetEnvironmentVariable("BASE_URL") ?? "http://localhost:5000";
    private readonly HttpClient _client = new();

    // ============================================================================
    // TEST 1: Health Endpoints Return 200
    // ============================================================================
    [Fact]
    public async Task HealthCheckLivenessReturns200()
    {
        var response = await _client.GetAsync($"{_baseUrl}/health/live");
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
    }

    [Fact]
    public async Task HealthCheckReadinessReturns200()
    {
        var response = await _client.GetAsync($"{_baseUrl}/health/ready");
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
    }

    // ============================================================================
    // TEST 2: Database Connectivity
    // ============================================================================
    [Fact]
    public async Task DatabaseIsConnected()
    {
        var response = await _client.GetAsync($"{_baseUrl}/api/v1/health/db");
        
        if (response.StatusCode != HttpStatusCode.OK)
        {
            var content = await response.Content.ReadAsStringAsync();
            Assert.Fail($"Database health check failed: {content}");
        }
    }

    // ============================================================================
    // TEST 3: Configuration Is Loaded
    // ============================================================================
    [Fact]
    public async Task ConfigurationIsLoaded()
    {
        var response = await _client.GetAsync($"{_baseUrl}/api/v1/config/status");
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        
        var content = await response.Content.ReadAsAsync<dynamic>();
        Assert.NotNull(content.environment);
        Assert.NotNull(content.version);
    }

    // ============================================================================
    // TEST 4: API Responds to Requests
    // ============================================================================
    [Fact]
    public async Task ApiRespondsToPing()
    {
        var response = await _client.GetAsync($"{_baseUrl}/api/v1/ping");
        Assert.True(response.IsSuccessStatusCode);
    }

    // ============================================================================
    // TEST 5: Critical Endpoints Are Accessible
    // ============================================================================
    [Theory]
    [InlineData("/api/v1/mortgages")]
    [InlineData("/api/v1/products")]
    [InlineData("/api/v1/eligibility")]
    [InlineData("/health/live")]
    [InlineData("/health/ready")]
    public async Task CriticalEndpointsAreAccessible(string endpoint)
    {
        var response = await _client.GetAsync($"{_baseUrl}{endpoint}");
        
        Assert.True(
            response.StatusCode != System.Net.HttpStatusCode.InternalServerError &&
            response.StatusCode != System.Net.HttpStatusCode.ServiceUnavailable,
            $"Endpoint {endpoint} returned {response.StatusCode}"
        );
    }
}
```

**Run as post-deployment smoke test in GitHub Actions:**
```yaml
- name: Run Smoke Tests
  run: dotnet test tests/PD.Smoke.Tests/PD.Smoke.Tests.csproj
  env:
    BASE_URL: https://deployed-app-url
```

---

## 6. DATABASE MIGRATION TESTS

Create `tests/PD.Database.Tests/MigrationTests.cs`:

```csharp
using System;
using System.Threading.Tasks;
using Microsoft.EntityFrameworkCore;
using Xunit;

namespace PD.Mortgages.Database.Tests;

public sealed class MigrationTests : IAsyncLifetime
{
    private DbContext? _dbContext;
    private string? _migrationFile;

    public async Task InitializeAsync()
    {
        // Create test database
        var connectionString = "Server=localhost;Database=test_mortgages;User=sa;Password=YourPassword123!";
        
        // ... setup DbContext with test database
        await Task.CompletedTask;
    }

    public async Task DisposeAsync()
    {
        _dbContext?.Dispose();
        await Task.CompletedTask;
    }

    // ============================================================================
    // TEST 1: Latest Migration Applies Successfully
    // ============================================================================
    [Fact]
    public async Task LatestMigrationApplies()
    {
        await _dbContext!.Database.MigrateAsync();
        
        // Verify schema is correct
        var schema = await _dbContext.Database.GetPendingMigrationsAsync();
        Assert.Empty(schema);
    }

    // ============================================================================
    // TEST 2: Migration Preserves Existing Data
    // ============================================================================
    [Fact]
    public async Task MigrationPreservesExistingData()
    {
        // Create test data
        var testApplication = new MortgageApplication
        {
            Id = Guid.NewGuid(),
            FirstName = "John",
            LastName = "Doe",
        };
        
        _dbContext!.Add(testApplication);
        await _dbContext.SaveChangesAsync();
        
        // Apply migration
        await _dbContext.Database.MigrateAsync();
        
        // Verify data still exists
        var retrieved = await _dbContext.Set<MortgageApplication>()
            .FirstOrDefaultAsync(x => x.Id == testApplication.Id);
        
        Assert.NotNull(retrieved);
        Assert.Equal("John", retrieved.FirstName);
    }

    // ============================================================================
    // TEST 3: Can Rollback Migration
    // ============================================================================
    [Fact]
    public async Task CanRollbackMigration()
    {
        // This would require EF Core migration history tracking
        // Verify migration can be reverted:
        
        // ... apply migration
        // ... verify tables exist
        // ... rollback
        // ... verify tables removed
    }

    // ============================================================================
    // TEST 4: Schema Matches Expected Structure
    // ============================================================================
    [Fact]
    public async Task SchemaHasRequiredColumns()
    {
        await _dbContext!.Database.MigrateAsync();
        
        // Verify MortgageApplication table structure
        var columns = await GetTableColumnsAsync("MortgageApplications");
        
        Assert.Contains("Id", columns);
        Assert.Contains("FirstName", columns);
        Assert.Contains("LastName", columns);
        Assert.Contains("Status", columns);
        Assert.Contains("Version", columns);
    }
}
```

---

## Implementation Checklist

### Phase 1: Setup ✅
- [x] Create test directories
- [x] Create Playwright E2E tests
- [x] Create k6 performance tests

### Phase 2: Configuration
- [ ] Update PlaywrightFixture with your app URLs
- [ ] Add staff credentials to environment
- [ ] Configure k6 for your environment
- [ ] Update test data (application IDs, customer info)

### Phase 3: Implement Security Tests
- [ ] Create AuthorizationBoundaryTests.cs
- [ ] Create SensitiveDataExposureTests.cs
- [ ] Add to CI pipeline

### Phase 4: Implement Contract Tests
- [ ] Create Pact tests for Mortgage→Products API
- [ ] Create Pact tests for Mortgage→Eligibility API
- [ ] Add Pact file generation to CI

### Phase 5: Implement Smoke Tests
- [ ] Create DeploymentSmokeTests.cs
- [ ] Add GitHub Actions workflow step
- [ ] Run after deployment completes

### Phase 6: Implement Database Tests
- [ ] Create MigrationTests.cs
- [ ] Test schema changes in CI
- [ ] Verify data preservation

---

## CI/CD Integration

Add to `.github/workflows/ci.yml`:

```yaml
  - name: Run E2E Tests
    run: dotnet test tests/PD.Mortgages.E2E.Tests/
    timeout-minutes: 10

  - name: Run Performance Tests (k6)
    run: k6 run --vus 5 --duration 60s tests/performance/warm-mode-load-test.js
    timeout-minutes: 5

  - name: Run Security Tests
    run: dotnet test tests/PD.Security.Tests/
    timeout-minutes: 5

  - name: Run Contract Tests (Pact)
    run: dotnet test tests/PD.Contract.Tests/
    timeout-minutes: 5

  - name: Run Database Tests
    run: dotnet test tests/PD.Database.Tests/
    timeout-minutes: 5
```

Add to deployment workflows (after deployment):

```yaml
  - name: Run Smoke Tests
    run: dotnet test tests/PD.Smoke.Tests/ 
    env:
      BASE_URL: ${{ secrets.DEPLOYED_URL }}
```

---

## Summary

You now have a comprehensive test infrastructure covering:

| Test Type | Framework | Tests | Status |
|-----------|-----------|-------|--------|
| E2E Browser | Playwright | 16+ | ✅ Implemented |
| Performance/Load | k6 | 7+ scenarios | ✅ Implemented |
| Security | xUnit | Templates | 📝 Template provided |
| API Contracts | Pact | Templates | 📝 Template provided |
| Smoke | xUnit | Templates | 📝 Template provided |
| Database | xUnit | Templates | 📝 Template provided |

**Next Steps:**
1. Run E2E tests: `dotnet test tests/PD.Mortgages.E2E.Tests/`
2. Run k6 load test: `k6 run tests/performance/warm-mode-load-test.js`
3. Create remaining test projects from templates
4. Integrate into CI/CD pipelines
5. Establish performance baselines and thresholds
