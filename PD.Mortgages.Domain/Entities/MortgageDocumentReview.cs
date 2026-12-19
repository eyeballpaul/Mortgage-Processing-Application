using PD.Mortgages.Domain.Types.Enums;

namespace PD.Mortgages.Domain.Entities;

public sealed record MortgageDocumentReview(
    MortgageDocumentType Type,
    IReadOnlyDictionary<string, string> Values,
    string? VerifiedBy,
    DateTime? VerifiedAtUtc)
{
    public MortgageDocumentAnalysis? Analysis { get; init; }
    public string? VerifiedByName { get; init; }
}

public sealed record MortgageDocumentAnalysis(string ClassifierId, double Confidence, DateTimeOffset AnalyzedAtUtc);
