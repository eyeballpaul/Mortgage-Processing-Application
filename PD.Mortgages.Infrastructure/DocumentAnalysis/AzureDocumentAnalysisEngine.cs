using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.RegularExpressions;
using Azure.Core;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging;
using PD.Mortgages.Abstractions.Services;
using PD.Mortgages.Application.Services;
using PD.Mortgages.Domain.Types.Enums;
using UglyToad.PdfPig;
using UglyToad.PdfPig.Core;
using UglyToad.PdfPig.Exceptions;

namespace PD.Mortgages.Infrastructure.DocumentAnalysis;

public sealed class AzureDocumentAnalysisEngine(
    HttpClient http,
    TokenCredential credential,
    IConfiguration configuration,
    ILogger<AzureDocumentAnalysisEngine> logger) : IDocumentAnalysisEngine
{
    private const int MaximumBytes = 4_000_000;
    private const double ClassificationThreshold = 0.65;
    private const string ApiVersion = "2024-11-30";
    private static readonly TokenRequestContext TokenContext = new(["https://cognitiveservices.azure.com/.default"]);

    public async Task<DocumentAnalysisResult> AnalyzeAsync(string fileName, byte[] contents, CancellationToken cancellationToken = default)
    {
        ValidateDocument(fileName, contents);
        try
        {
            return await AnalyzeCoreAsync(contents, cancellationToken);
        }
        catch (Exception exception) when (exception is HttpRequestException or Azure.RequestFailedException
            or Azure.Identity.AuthenticationFailedException or JsonException or KeyNotFoundException
            or InvalidOperationException or FormatException ||
            exception is OperationCanceledException && !cancellationToken.IsCancellationRequested)
        {
            logger.LogWarning("Document analysis failed due to a transport, authentication or response error ({ErrorType}).",
                exception.GetType().Name);
            throw new DocumentAnalysisUnavailableException("Document analysis is temporarily unavailable.");
        }
    }

    private async Task<DocumentAnalysisResult> AnalyzeCoreAsync(byte[] contents, CancellationToken cancellationToken)
    {
        var endpointSetting = configuration["DocumentAnalysis:Endpoint"];
        var classifier = configuration["DocumentAnalysis:ClassifierId"];
        if (!Uri.TryCreate(endpointSetting, UriKind.Absolute, out var endpoint) ||
            endpoint.Scheme != Uri.UriSchemeHttps || !string.IsNullOrEmpty(endpoint.UserInfo) ||
            endpoint.AbsolutePath != "/" || !string.IsNullOrEmpty(endpoint.Query) || !string.IsNullOrEmpty(endpoint.Fragment) ||
            string.IsNullOrWhiteSpace(classifier) || !Regex.IsMatch(classifier, @"^[a-zA-Z0-9][a-zA-Z0-9._~-]{1,63}$"))
            throw new DocumentAnalysisUnavailableException("Document analysis is not configured.");

        var classified = await RunOperationAsync(endpoint, $"documentClassifiers/{classifier}",
            $"_overload=classifyDocument&split=none&api-version={ApiVersion}", contents, cancellationToken);
        var documents = classified.GetProperty("analyzeResult").GetProperty("documents");
        if (documents.GetArrayLength() != 1)
            throw new DocumentAnalysisUnavailableException("The classifier did not return one complete document.");
        var document = documents[0];
        var confidence = document.GetProperty("confidence").GetDouble();
        if (!double.IsFinite(confidence) || confidence is < 0 or > 1)
            throw new DocumentAnalysisUnavailableException("The classifier returned an invalid confidence score.");
        var type = confidence >= ClassificationThreshold ? document.GetProperty("docType").GetString() switch
        {
            "proof-of-address" => MortgageDocumentType.ProofOfAddress,
            "proof-of-income" => MortgageDocumentType.ProofOfIncome,
            "proof-of-identity" => MortgageDocumentType.ProofOfIdentity,
            _ => MortgageDocumentType.Unclassified
        } : MortgageDocumentType.Unclassified;

        if (type == MortgageDocumentType.Unclassified)
            return new DocumentAnalysisResult(type, new Dictionary<string, string>(), classifier, confidence);

        var layout = await RunOperationAsync(endpoint, "documentModels/prebuilt-layout",
            $"_overload=analyzeDocument&features=keyValuePairs&api-version={ApiVersion}", contents, cancellationToken);
        return new DocumentAnalysisResult(type, ExtractValues(type, layout), classifier, confidence);
    }

    private static void ValidateDocument(string fileName, byte[] contents)
    {
        if (contents.Length == 0 || contents.Length > MaximumBytes)
            throw new ArgumentException("Document analysis accepts files up to 4,000,000 bytes.");
        var extension = Path.GetExtension(fileName);
        if (extension.Equals(".pdf", StringComparison.OrdinalIgnoreCase))
        {
            try
            {
                using var pdf = PdfDocument.Open(contents, ParsingOptions.LenientParsingOff);
                if (pdf.IsEncrypted)
                    throw new ArgumentException("Encrypted PDFs cannot be analysed.");
                if (pdf.NumberOfPages is < 1 or > 2)
                    throw new ArgumentException("Document analysis accepts PDFs with one or two pages only.");
            }
            catch (PdfDocumentEncryptedException)
            {
                throw new ArgumentException("Encrypted PDFs cannot be analysed.");
            }
            catch (PdfDocumentFormatException)
            {
                throw new ArgumentException("The PDF is invalid or cannot be read.");
            }
            return;
        }
        if (!extension.Equals(".png", StringComparison.OrdinalIgnoreCase) &&
            !extension.Equals(".jpg", StringComparison.OrdinalIgnoreCase) &&
            !extension.Equals(".jpeg", StringComparison.OrdinalIgnoreCase))
            throw new ArgumentException("Document analysis supports PDF, PNG and JPEG files only.");
    }

    private async Task<JsonElement> RunOperationAsync(Uri endpoint, string modelPath, string query, byte[] contents,
        CancellationToken cancellationToken)
    {
        var start = new Uri(endpoint, $"documentintelligence/{modelPath}:analyze?{query}");
        using var request = new HttpRequestMessage(HttpMethod.Post, start)
        {
            Content = JsonContent.Create(new { base64Source = Convert.ToBase64String(contents) })
        };
        await AuthorizeAsync(request, cancellationToken);
        using var response = await http.SendAsync(request, cancellationToken);
        if (response.StatusCode != HttpStatusCode.Accepted ||
            !response.Headers.TryGetValues("Operation-Location", out var locations) ||
            !Uri.TryCreate(locations.SingleOrDefault(), UriKind.Absolute, out var location) ||
            !IsExpectedOperation(endpoint, modelPath, location))
            throw new DocumentAnalysisUnavailableException("Document analysis could not be started. Its outcome may be unknown.");

        try
        {
            for (var attempt = 0; attempt < 30; attempt++)
            {
                await Task.Delay(TimeSpan.FromSeconds(2), cancellationToken);
                using var poll = new HttpRequestMessage(HttpMethod.Get, location);
                await AuthorizeAsync(poll, cancellationToken);
                using var pollResponse = await http.SendAsync(poll, cancellationToken);
                if (!pollResponse.IsSuccessStatusCode)
                    throw new DocumentAnalysisUnavailableException("Document analysis status could not be retrieved.");
                using var payload = JsonDocument.Parse(await pollResponse.Content.ReadAsStreamAsync(cancellationToken));
                var root = payload.RootElement;
                var status = root.GetProperty("status").GetString();
                if (status == "succeeded") return root.Clone();
                if (status is not ("notStarted" or "running"))
                    throw new DocumentAnalysisUnavailableException("Document analysis did not complete successfully.");
            }
            throw new DocumentAnalysisUnavailableException("Document analysis timed out; its outcome may be unknown.");
        }
        finally
        {
            using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(5));
            try
            {
                using var delete = new HttpRequestMessage(HttpMethod.Delete, location);
                await AuthorizeAsync(delete, timeout.Token);
                using var deleted = await http.SendAsync(delete, timeout.Token);
                if (!deleted.IsSuccessStatusCode)
                    logger.LogWarning("Document Intelligence result deletion returned HTTP {Status}.", (int)deleted.StatusCode);
            }
            catch (Exception exception) when (exception is HttpRequestException or OperationCanceledException or Azure.Identity.AuthenticationFailedException)
            {
                logger.LogWarning("Document Intelligence result deletion could not be confirmed.");
            }
        }
    }

    private async Task AuthorizeAsync(HttpRequestMessage request, CancellationToken cancellationToken)
    {
        var token = await credential.GetTokenAsync(TokenContext, cancellationToken);
        request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", token.Token);
    }

    private static bool IsExpectedOperation(Uri endpoint, string modelPath, Uri location) =>
        location.Scheme == Uri.UriSchemeHttps &&
        string.Equals(location.Host, endpoint.Host, StringComparison.OrdinalIgnoreCase) &&
        location.Port == endpoint.Port && string.IsNullOrEmpty(location.UserInfo) &&
        string.IsNullOrEmpty(location.Fragment) &&
        location.AbsolutePath.StartsWith($"/documentintelligence/{modelPath}/analyzeResults/", StringComparison.Ordinal) &&
        location.Query == $"?api-version={ApiVersion}";

    private static IReadOnlyDictionary<string, string> ExtractValues(MortgageDocumentType type, JsonElement payload)
    {
        var result = new Dictionary<string, string>();
        var duplicates = new HashSet<string>();
        if (!payload.GetProperty("analyzeResult").TryGetProperty("keyValuePairs", out var pairs))
            return result;
        foreach (var pair in pairs.EnumerateArray())
        {
            if (!pair.TryGetProperty("key", out var key) || !key.TryGetProperty("content", out var keyContent) ||
                !pair.TryGetProperty("value", out var value) || !value.TryGetProperty("content", out var valueContent))
                continue;
            var name = (type, keyContent.GetString()?.Trim().TrimEnd(':').ToLowerInvariant()) switch
            {
                (MortgageDocumentType.ProofOfIncome, "gross pay") => "GrossPay",
                (MortgageDocumentType.ProofOfIncome, "pay period") => "PayPeriod",
                (MortgageDocumentType.ProofOfAddress, "address") => "Address",
                (MortgageDocumentType.ProofOfAddress, "statement date") => "DocumentDate",
                (MortgageDocumentType.ProofOfIdentity, "document kind") => "DocumentKind",
                (MortgageDocumentType.ProofOfIdentity, "expiry date") => "ExpiryDate",
                _ => null
            };
            var text = valueContent.GetString()?.Trim();
            if (name is null || string.IsNullOrEmpty(text) || text.Length > 500 || duplicates.Contains(name))
                continue;
            if (!result.TryAdd(name, text))
            {
                result.Remove(name);
                duplicates.Add(name);
            }
        }
        return result;
    }
}
