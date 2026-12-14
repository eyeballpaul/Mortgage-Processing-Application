using PD.Mortgages.Domain.Types.Enums;

namespace PD.Mortgages.Application.Models;

public sealed record MortgageDocumentReviewDto(
    Guid DocumentId,
    MortgageDocumentType Type,
    IReadOnlyDictionary<string, string> Values,
    string? VerifiedBy,
    DateTime? VerifiedAtUtc);

public sealed record MortgageDocumentReviewsDto(
    long ApplicationVersion,
    IReadOnlyList<MortgageDocumentReviewDto> Reviews);
