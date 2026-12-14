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
    DateTime? VerifiedAtUtc);

public sealed record DocumentReviewsResponse(long ApplicationVersion, IReadOnlyList<DocumentReviewResponse> Reviews);

public sealed record UpdateDocumentReviewRequest(
    [property: JsonRequired] DocumentTypeContract Type,
    [property: JsonRequired] IReadOnlyDictionary<string, string> Values);

public sealed record UpdateDocumentVerificationRequest([property: JsonRequired] bool Verified);
