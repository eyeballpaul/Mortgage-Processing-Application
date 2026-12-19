using System.Text.Json.Serialization;

namespace PD.Mortgages.Contracts;

public enum DocumentTypeContract
{
    Unclassified,
    ProofOfAddress,
    ProofOfIncome,
    ProofOfIdentity
}

public sealed record DocumentReviewResponse(
    Guid DocumentId,
    DocumentTypeContract Type,
    IReadOnlyDictionary<string, string> Values,
    string? VerifiedBy,
    DateTime? VerifiedAtUtc)
{
    public DocumentAnalysisMetadataResponse? Analysis { get; init; }
    public string? VerifiedByName { get; init; }
}

/// <summary>Identifies the classifier and time of an automatic document analysis.</summary>
public sealed record DocumentAnalysisMetadataResponse(string ClassifierId, double Confidence, DateTimeOffset AnalyzedAtUtc);

public sealed record DocumentReviewsResponse(long ApplicationVersion, IReadOnlyList<DocumentReviewResponse> Reviews);

public sealed record UpdateDocumentReviewRequest(
    [property: JsonRequired] DocumentTypeContract Type,
    [property: JsonRequired] IReadOnlyDictionary<string, string> Values);

public sealed record UpdateDocumentVerificationRequest([property: JsonRequired] bool Verified);
