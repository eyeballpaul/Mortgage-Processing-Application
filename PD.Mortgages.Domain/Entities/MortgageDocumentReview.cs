using PD.Mortgages.Domain.Types.Enums;

namespace PD.Mortgages.Domain.Entities;

public sealed record MortgageDocumentReview(
    MortgageDocumentType Type,
    IReadOnlyDictionary<string, string> Values,
    string? VerifiedBy,
    DateTime? VerifiedAtUtc);
