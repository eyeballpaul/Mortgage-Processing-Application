using PD.Mortgages.Abstractions.Security;
using PD.Mortgages.Abstractions.Services;
using PD.Mortgages.Domain.Types.Enums;

namespace PD.Mortgages.Abstractions.Models;

public sealed record ApplicationCorrectionValuesDto(
    string FirstName, string LastName, string Email, string PhoneNumber,
    decimal PropertyValue, decimal Deposit, decimal AnnualIncome, decimal MonthlyCommitments,
    EmploymentType EmploymentType);

public sealed record ApplicationCorrectionDto(
    Guid Id, DateTimeOffset CorrectedAt, string StaffId, string? StaffName, string Reason,
    ApplicationCorrectionValuesDto Before, ApplicationCorrectionValuesDto After, bool FinancialDetailsChanged);

public sealed record FinancialCorrectionReviewDto(
    Guid CorrectionId, DecisionInPrincipleDto Decision, bool ProductEligible, MortgageProductDto? CurrentProduct,
    DateTimeOffset AssessedAt, string AssessedBy, string? AssessedByName,
    DateTimeOffset? ConfirmedAt, string? ConfirmedBy, string? ConfirmedByName);

public sealed record ApplicationCorrectionHistoryDto(
    long Version, IReadOnlyList<ApplicationCorrectionDto> Corrections,
    bool FinancialReviewRequired, FinancialCorrectionReviewDto? FinancialReview)
{
    public IReadOnlyList<FinancialCorrectionReviewDto> PreviousFinancialReviews { get; init; } = [];
}
