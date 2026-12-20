using System.Net;
using System.Text;
using System.Text.Json;
using Azure.Core;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using PD.Mortgages.Abstractions.Services;
using PD.Mortgages.Application.Services;
using PD.Mortgages.Domain.Types.Enums;
using PD.Mortgages.Infrastructure.DocumentAnalysis;

namespace PD.Mortgages.Tests;

public sealed class AzureDocumentAnalysisEngineTests
{
    [Fact]
    public async Task ClassifiesAndExtractsOnlyRecognizedUnambiguousValues()
    {
        var handler = new Handler(0.94);
        var engine = CreateEngine(handler);
        var result = await engine.AnalyzeAsync("sample.png", [1, 2, 3], TestContext.Current.CancellationToken);

        Assert.Equal(MortgageDocumentType.ProofOfIncome, result.Type);
        Assert.Equal("GBP 3000", result.Values["GrossPay"]);
        Assert.Equal("Monthly", result.Values["PayPeriod"]);
        Assert.Equal(2, handler.Starts);
        Assert.Equal(2, handler.Deletes);
    }

    [Theory]
    [InlineData("proof-of-address", MortgageDocumentType.Unclassified, 0.649)]
    [InlineData("proof-of-address", MortgageDocumentType.ProofOfAddress, 0.65)]
    [InlineData("proof-of-address", MortgageDocumentType.ProofOfAddress, 0.68)]
    [InlineData("proof-of-identity", MortgageDocumentType.ProofOfIdentity, 0.65)]
    [InlineData("proof-of-income", MortgageDocumentType.ProofOfIncome, 0.65)]
    public async Task ClassificationThresholdControlsExtraction(string documentType, MortgageDocumentType expectedType, double confidence)
    {
        var handler = new Handler(confidence) { DocumentType = documentType };
        var result = await CreateEngine(handler).AnalyzeAsync("sample.png", [1], TestContext.Current.CancellationToken);
        var classified = expectedType != MortgageDocumentType.Unclassified;
        Assert.Equal(expectedType, result.Type);
        if (expectedType == MortgageDocumentType.ProofOfIncome)
            Assert.Equal("GBP 3000", result.Values["GrossPay"]);
        else
            Assert.Empty(result.Values);
        Assert.Equal(classified ? 2 : 1, handler.Starts);
        Assert.Equal(classified ? 2 : 1, handler.Deletes);
    }

    [Fact]
    public async Task RejectsInvalidAndOversizedDocumentsBeforeCallingAzure()
    {
        var handler = new Handler(0.9);
        var engine = CreateEngine(handler);
        await Assert.ThrowsAsync<ArgumentException>(() =>
            engine.AnalyzeAsync("invalid.pdf", "%PDF-1.7"u8.ToArray(), TestContext.Current.CancellationToken));
        await Assert.ThrowsAsync<ArgumentException>(() =>
            engine.AnalyzeAsync("large.png", new byte[4_000_001], TestContext.Current.CancellationToken));
        Assert.Equal(0, handler.Starts);
    }

    [Fact]
    public async Task NeverSendsCredentialsToAnUnexpectedOperationLocation()
    {
        var handler = new Handler(0.9) { ForeignLocation = true };
        await Assert.ThrowsAsync<DocumentAnalysisUnavailableException>(() =>
            CreateEngine(handler).AnalyzeAsync("sample.png", [1], TestContext.Current.CancellationToken));
        Assert.Equal(1, handler.Starts);
        Assert.Equal(0, handler.Deletes);
    }

    [Fact]
    public async Task ReportsNetworkFailureAsUnavailable()
    {
        var handler = new Handler(0.9) { FailTransport = true };
        await Assert.ThrowsAsync<DocumentAnalysisUnavailableException>(() =>
            CreateEngine(handler).AnalyzeAsync("sample.png", [1], TestContext.Current.CancellationToken));
    }

    private static AzureDocumentAnalysisEngine CreateEngine(Handler handler)
    {
        var config = new ConfigurationBuilder().AddInMemoryCollection(new Dictionary<string, string?>
        {
            ["DocumentAnalysis:Endpoint"] = "https://example.cognitiveservices.azure.com/",
            ["DocumentAnalysis:ClassifierId"] = "demo-v1"
        }).Build();
        return new AzureDocumentAnalysisEngine(new HttpClient(handler), new TestCredential(), config,
            NullLogger<AzureDocumentAnalysisEngine>.Instance);
    }

    private sealed class TestCredential : TokenCredential
    {
        public override AccessToken GetToken(TokenRequestContext requestContext, CancellationToken cancellationToken) =>
            new("test-token", DateTimeOffset.UtcNow.AddMinutes(5));

        public override ValueTask<AccessToken> GetTokenAsync(TokenRequestContext requestContext, CancellationToken cancellationToken) =>
            ValueTask.FromResult(GetToken(requestContext, cancellationToken));
    }

    private sealed class Handler(double confidence) : HttpMessageHandler
    {
        public bool ForeignLocation { get; init; }
        public bool FailTransport { get; init; }
        public string DocumentType { get; init; } = "proof-of-income";
        public int Starts { get; private set; }
        public int Deletes { get; private set; }

        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            if (FailTransport) throw new HttpRequestException("Network unavailable");
            if (request.Method == HttpMethod.Post)
            {
                Starts++;
                var model = request.RequestUri!.AbsolutePath.Contains("documentClassifiers", StringComparison.Ordinal)
                    ? "documentClassifiers/demo-v1" : "documentModels/prebuilt-layout";
                var host = ForeignLocation ? "other.example" : "example.cognitiveservices.azure.com";
                var response = new HttpResponseMessage(HttpStatusCode.Accepted);
                response.Headers.Add("Operation-Location",
                    $"https://{host}/documentintelligence/{model}/analyzeResults/00000000-0000-0000-0000-000000000001?api-version=2024-11-30");
                return Task.FromResult(response);
            }
            if (request.Method == HttpMethod.Delete)
            {
                Deletes++;
                return Task.FromResult(new HttpResponseMessage(HttpStatusCode.NoContent));
            }
            var json = request.RequestUri!.AbsolutePath.Contains("documentClassifiers", StringComparison.Ordinal)
                ? JsonSerializer.Serialize(new { status = "succeeded", analyzeResult = new { documents = new[] { new { docType = DocumentType, confidence } } } })
                : """{"status":"succeeded","analyzeResult":{"keyValuePairs":[{"key":{"content":"Gross pay:"},"value":{"content":"GBP 3000"}},{"key":{"content":"Pay period"},"value":{"content":"Monthly"}}]}}""";
            return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK)
            {
                Content = new StringContent(json, Encoding.UTF8, "application/json")
            });
        }
    }
}
