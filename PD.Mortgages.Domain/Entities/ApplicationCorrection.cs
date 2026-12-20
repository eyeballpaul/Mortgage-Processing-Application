using PD.Mortgages.Domain.Types.Enums;

namespace PD.Mortgages.Domain.Entities;

public sealed record ApplicationCorrectionValues(
    string FirstName, string LastName, string Email, string PhoneNumber,
    decimal PropertyValue, decimal Deposit, decimal AnnualIncome, decimal MonthlyCommitments,
    EmploymentType EmploymentType);

public sealed record ApplicationCorrection(
    Guid Id, DateTime CorrectedAtUtc, string StaffId, string? StaffName, string Reason,
    ApplicationCorrectionValues Before, ApplicationCorrectionValues After, bool FinancialDetailsChanged);

public sealed record FinancialCorrectionReview(
    Guid CorrectionId, DecisionInPrincipleResult Decision, bool ProductEligible,
    SelectedMortgageProductSnapshot? CurrentProduct, DateTime AssessedAtUtc,
    string AssessedBy, string? AssessedByName, DateTime? ConfirmedAtUtc = null,
    string? ConfirmedBy = null, string? ConfirmedByName = null);
