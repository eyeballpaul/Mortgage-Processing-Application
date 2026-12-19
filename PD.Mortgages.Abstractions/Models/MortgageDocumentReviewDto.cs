using PD.Mortgages.Domain.Types.Enums;

namespace PD.Mortgages.Application.Models;

public sealed record MortgageDocumentReviewDto(
    Guid DocumentId,
    MortgageDocumentType Type,
    IReadOnlyDictionary<string, string> Values,
    string? VerifiedBy,
    DateTime? VerifiedAtUtc)
{
    public DocumentAnalysisMetadataDto? Analysis { get; init; }
    public string? VerifiedByName { get; init; }
}

public sealed record DocumentAnalysisMetadataDto(string ClassifierId, double Confidence, DateTimeOffset AnalyzedAtUtc);

public sealed record MortgageDocumentReviewsDto(
    long ApplicationVersion,
    IReadOnlyList<MortgageDocumentReviewDto> Reviews);
