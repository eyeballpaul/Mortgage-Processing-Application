using PD.Mortgages.Abstractions.Security;
using PD.Mortgages.Abstractions.Services;
using PD.Mortgages.Domain.Types.Enums;

namespace PD.Mortgages.Abstractions.Models;

public sealed record MortgageApplicationDto(
    Guid Id,
    DateTime CreatedAtUtc,
    DateTime UpdatedAtUtc,
    ApplicationStatus Status,
    string? FirstName,
    string? LastName,
    string? Email,
    string? PhoneNumber,
    decimal? PropertyValue,
    decimal? Deposit,
    decimal? AnnualIncome,
    decimal? MonthlyCommitments,
    EmploymentType? EmploymentType,
    bool CreditCheckConsent,
    bool ConsentsRecorded,
    DecisionInPrincipleDto? DecisionInPrinciple,
    string? SelectedProductId,
    IReadOnlyList<MortgageDocumentDto> Documents,
    string? CreatedByEmployeeId,
    long Version,
    MortgageProductDto? SelectedProduct = null)
{
    public string? CreatedByEmployeeName { get; init; }
    public DateTimeOffset? LastCorrectedAt { get; init; }
    public bool FinancialCorrectionReviewRequired { get; init; }
    public bool FinancialCorrectionFollowUpRequired { get; init; }
}
