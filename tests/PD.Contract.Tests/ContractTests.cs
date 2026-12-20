namespace PD.Contract.Tests;

/// <summary>
/// Sample Pact interactions exercised with a mock HTTP server. These examples
/// do not call the application consumers or verify the providers.
/// </summary>
[CollectionDefinition("Contract Tests", DisableParallelization = true)]
public class ContractTestCollection
{
}

[Collection("Contract Tests")]
public sealed class MortgageProductsApiContractTests
{
    private readonly IPactBuilderV3 _pactBuilder =
        Pact.V3("MortgageApi", "ProductsApi", new PactConfig
        {
            PactDir = System.IO.Path.Combine(AppContext.BaseDirectory, "pacts")
        }).WithHttpInteractions();

    // ============================================================================
    // TEST 1: Mortgage API Gets Available Products List
    // Purpose: Verify that Products API returns expected product structure
    // ============================================================================
    [Fact]
    public async Task MortgageApiCanRetrieveAvailableProducts()
    {
        // Define the expected interaction
        _pactBuilder
            .UponReceiving("a request for available mortgage products")
            .Given("products exist for the requested criteria")
            .WithRequest(HttpMethod.Get, "/api/v1/products")
            .WithQuery("loanAmount", "300000")
            .WithQuery("propertyValue", "350000")
            .WithQuery("term", "25")
            .WillRespond()
            .WithStatus(HttpStatusCode.OK)
            .WithHeader("Content-Type", "application/json; charset=utf-8")
            .WithJsonBody(new
            {
                items = new object[]
                {
                    new
                    {
                        id = "prod-001",
                        name = "Fixed Rate 4.5%",
                        rateType = "fixed",
                        rate = 4.5m,
                        term = 25,
                        monthlyPayment = 1520.06m,
                        features = new[] { "flexible-payments", "overpayment-allowed" }
                    }
                },
                total = 1,
                pageNumber = 1,
                pageSize = 20
            });

        // Execute the interaction and verify
        await _pactBuilder.VerifyAsync(async context =>
        {
            using var client = new HttpClient { BaseAddress = context.MockServerUri };
            var response = await client.GetAsync("/api/v1/products?loanAmount=300000&propertyValue=350000&term=25");

            Assert.True(response.IsSuccessStatusCode, 
                $"Products API returned {response.StatusCode}");

            var content = await response.Content.ReadAsStringAsync();
            var json = JsonSerializer.Deserialize<JsonElement>(content);

            // Verify required fields exist
            Assert.True(json.TryGetProperty("items", out _), "Response missing 'items' field");
            Assert.True(json.TryGetProperty("total", out var total), "Response missing 'total' field");
            Assert.True(total.GetInt32() >= 0, "Total should be non-negative");
        });
    }

    // ============================================================================
    // TEST 2: Product Response Contains Required Fields
    // Purpose: Verify products always have the required fields for decision-making
    // ============================================================================
    [Fact]
    public async Task ProductResponseContainsAllRequiredFields()
    {
        _pactBuilder
            .UponReceiving("a request for a single product")
            .Given("a specific product exists")
            .WithRequest(HttpMethod.Get, "/api/v1/products/prod-001")
            .WillRespond()
            .WithStatus(HttpStatusCode.OK)
            .WithHeader("Content-Type", "application/json; charset=utf-8")
            .WithJsonBody(new
            {
                id = "prod-001",
                name = "Fixed Rate 4.5%",
                rateType = "fixed",
                rate = 4.5m,
                term = 25,
                monthlyPayment = 1520.06m,
                features = new[] { "flexible-payments" },
                isAvailable = true,
                minLoanAmount = 50000,
                maxLoanAmount = 500000,
                createdAt = DateTime.UtcNow.ToString("O"),
                lastModifiedAt = DateTime.UtcNow.ToString("O")
            });

        await _pactBuilder.VerifyAsync(async context =>
        {
            using var client = new HttpClient { BaseAddress = context.MockServerUri };
            var response = await client.GetAsync("/api/v1/products/prod-001");

            Assert.True(response.IsSuccessStatusCode);

            var content = await response.Content.ReadAsStringAsync();
            var json = JsonSerializer.Deserialize<JsonElement>(content);

            // Verify critical fields
            var requiredFields = new[] { "id", "name", "rate", "term", "monthlyPayment", "isAvailable" };
            foreach (var field in requiredFields)
            {
                Assert.True(json.TryGetProperty(field, out _),
                    $"Product response missing required field: {field}");
            }
        });
    }

    // ============================================================================
    // TEST 3: Product Rates Are Decimal Numbers
    // Purpose: Verify that interest rates are decimal types (not strings or ints)
    // ============================================================================
    [Fact]
    public async Task ProductRatesAreDecimalNumbers()
    {
        _pactBuilder
            .UponReceiving("a request for product details")
            .Given("product rate is decimal")
            .WithRequest(HttpMethod.Get, "/api/v1/products/prod-001/rates")
            .WillRespond()
            .WithStatus(HttpStatusCode.OK)
            .WithHeader("Content-Type", "application/json; charset=utf-8")
            .WithJsonBody(new
            {
                baseRate = 4.5m,
                ltvAdj = 0.25m,
                riskAdj = 0.0m,
                effectiveRate = 4.75m
            });

        await _pactBuilder.VerifyAsync(async context =>
        {
            using var client = new HttpClient { BaseAddress = context.MockServerUri };
            var response = await client.GetAsync("/api/v1/products/prod-001/rates");

            Assert.True(response.IsSuccessStatusCode);

            var content = await response.Content.ReadAsStringAsync();
            var json = JsonSerializer.Deserialize<JsonElement>(content);

            // Verify rates are numbers
            Assert.Equal(JsonValueKind.Number, json.GetProperty("baseRate").ValueKind);
            Assert.Equal(JsonValueKind.Number, json.GetProperty("effectiveRate").ValueKind);
        });
    }

    // ============================================================================
    // TEST 4: 404 When Product Not Found
    // Purpose: Verify that requesting a non-existent product returns 404, not 500
    // ============================================================================
    [Fact]
    public async Task ProductNotFoundReturns404()
    {
        _pactBuilder
            .UponReceiving("a request for a non-existent product")
            .Given("product does not exist")
            .WithRequest(HttpMethod.Get, "/api/v1/products/nonexistent-id")
            .WillRespond()
            .WithStatus(HttpStatusCode.NotFound)
            .WithHeader("Content-Type", "application/json; charset=utf-8")
            .WithJsonBody(new { error = "Product not found" });

        await _pactBuilder.VerifyAsync(async context =>
        {
            using var client = new HttpClient { BaseAddress = context.MockServerUri };
            var response = await client.GetAsync("/api/v1/products/nonexistent-id");

            Assert.Equal(HttpStatusCode.NotFound, response.StatusCode);
        });
    }
}

[Collection("Contract Tests")]
public sealed class MortgageEligibilityApiContractTests
{
    private readonly IPactBuilderV3 _pactBuilder =
        Pact.V3("MortgageApi", "EligibilityApi", new PactConfig
        {
            PactDir = System.IO.Path.Combine(AppContext.BaseDirectory, "pacts")
        }).WithHttpInteractions();

    // ============================================================================
    // TEST 5: Eligibility Check Returns Structured Decision
    // Purpose: Verify that eligibility API returns expected decision structure
    // ============================================================================
    [Fact]
    public async Task EligibilityCheckReturnsStructuredDecision()
    {
        _pactBuilder
            .UponReceiving("a request to check applicant eligibility")
            .Given("applicant is eligible for a mortgage")
            .WithRequest(HttpMethod.Post, "/api/v1/eligibility/check")
            .WithHeader("Content-Type", "application/json")
            .WithJsonBody(new
            {
                loanAmount = 300000,
                propertyValue = 350000,
                loanTerm = 25,
                incomeType = "employed",
                monthlyIncome = 5000
            })
            .WillRespond()
            .WithStatus(HttpStatusCode.OK)
            .WithHeader("Content-Type", "application/json; charset=utf-8")
            .WithJsonBody(new
            {
                isEligible = true,
                decisionCode = "APPROVED",
                maxLoanAmount = 300000,
                ltv = 85.7m,
                dtiRatio = 60.0m,
                remarks = "Within acceptable lending parameters"
            });

        await _pactBuilder.VerifyAsync(async context =>
        {
            using var client = new HttpClient { BaseAddress = context.MockServerUri };
            var response = await client.PostAsJsonAsync("/api/v1/eligibility/check", new
            {
                loanAmount = 300000,
                propertyValue = 350000,
                loanTerm = 25,
                incomeType = "employed",
                monthlyIncome = 5000
            });

            Assert.True(response.IsSuccessStatusCode);

            var content = await response.Content.ReadAsStringAsync();
            var json = JsonSerializer.Deserialize<JsonElement>(content);

            // Verify required fields
            Assert.True(json.TryGetProperty("isEligible", out var isEligible),
                "Response missing 'isEligible' field");
            Assert.True(json.TryGetProperty("decisionCode", out _),
                "Response missing 'decisionCode' field");
        });
    }

    // ============================================================================
    // TEST 6: Eligibility Decision Codes Are Consistent
    // Purpose: Verify that decision codes match expected enumeration
    // ============================================================================
    [Theory]
    [InlineData("APPROVED")]
    [InlineData("REJECTED")]
    [InlineData("CONDITIONAL")]
    public async Task EligibilityDecisionCodesAreValid(string decisionCode)
    {
        _pactBuilder
            .UponReceiving($"a check with decision code {decisionCode}")
            .Given($"applicant receives {decisionCode} decision")
            .WithRequest(HttpMethod.Post, "/api/v1/eligibility/decide")
            .WithHeader("Content-Type", "application/json")
            .WithJsonBody(new { applicantId = "123" })
            .WillRespond()
            .WithStatus(HttpStatusCode.OK)
            .WithHeader("Content-Type", "application/json; charset=utf-8")
            .WithJsonBody(new
            {
                decisionCode = decisionCode,
                isEligible = decisionCode != "REJECTED"
            });

        await _pactBuilder.VerifyAsync(async context =>
        {
            using var client = new HttpClient { BaseAddress = context.MockServerUri };
            var response = await client.PostAsJsonAsync("/api/v1/eligibility/decide", 
                new { applicantId = "123" });

            Assert.True(response.IsSuccessStatusCode);

            var content = await response.Content.ReadAsStringAsync();
            var json = JsonSerializer.Deserialize<JsonElement>(content);

            var returnedCode = json.GetProperty("decisionCode").GetString();
            Assert.NotNull(returnedCode);
            Assert.True(new[] { "APPROVED", "REJECTED", "CONDITIONAL" }.Contains(returnedCode));
        });
    }

    // ============================================================================
    // TEST 7: Invalid Eligibility Request Returns Error
    // Purpose: Verify that eligibility API validates input and returns 400
    // ============================================================================
    [Fact]
    public async Task InvalidEligibilityRequestReturnsBadRequest()
    {
        _pactBuilder
            .UponReceiving("an eligibility check with invalid data")
            .Given("request contains invalid values")
            .WithRequest(HttpMethod.Post, "/api/v1/eligibility/check")
            .WithHeader("Content-Type", "application/json")
            .WithJsonBody(new
            {
                loanAmount = -100000, // Negative loan amount is invalid
                propertyValue = 350000,
                loanTerm = 25,
                incomeType = "employed",
                monthlyIncome = 5000
            })
            .WillRespond()
            .WithStatus(HttpStatusCode.BadRequest)
            .WithHeader("Content-Type", "application/json; charset=utf-8")
            .WithJsonBody(new
            {
                error = "Invalid input",
                details = "Loan amount must be positive"
            });

        await _pactBuilder.VerifyAsync(async context =>
        {
            using var client = new HttpClient { BaseAddress = context.MockServerUri };
            var response = await client.PostAsJsonAsync("/api/v1/eligibility/check", new
            {
                loanAmount = -100000,
                propertyValue = 350000,
                loanTerm = 25,
                incomeType = "employed",
                monthlyIncome = 5000
            });

            Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
        });
    }
}
