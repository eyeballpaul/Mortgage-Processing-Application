using System.Text.Json.Serialization;

namespace PD.Mortgages.Contracts;

/// <summary>Values staff can correct on a submitted application; consent and product selection are excluded.</summary>
public sealed record CorrectionValuesContract(
    [property: JsonRequired] string FirstName, [property: JsonRequired] string LastName,
    [property: JsonRequired] string Email, [property: JsonRequired] string PhoneNumber,
    [property: JsonRequired] decimal PropertyValue, [property: JsonRequired] decimal Deposit,
    [property: JsonRequired] decimal AnnualIncome, [property: JsonRequired] decimal MonthlyCommitments,
    [property: JsonRequired] EmploymentTypeContract EmploymentType);

/// <summary>A staff correction and its reason.</summary>
public sealed record CorrectApplicationRequest(
    [property: JsonRequired] CorrectionValuesContract Values, [property: JsonRequired] string Reason);

/// <summary>A staff correction with the previous and corrected values.</summary>
public sealed record ApplicationCorrectionResponse(
    Guid Id, DateTimeOffset CorrectedAt, string StaffId, string? StaffName, string Reason,
    CorrectionValuesContract Before, CorrectionValuesContract After, bool FinancialDetailsChanged);

/// <summary>A fresh indicative assessment and product eligibility check for corrected details.</summary>
public sealed record FinancialCorrectionReviewResponse(
    Guid CorrectionId, DecisionResponse Decision, bool ProductEligible, ProductResponse? CurrentProduct,
    DateTimeOffset AssessedAt, string AssessedBy, string? AssessedByName,
    DateTimeOffset? ConfirmedAt, string? ConfirmedBy, string? ConfirmedByName);

/// <summary>Correction history and the current financial review state.</summary>
public sealed record ApplicationCorrectionHistoryResponse(
    long Version, IReadOnlyList<ApplicationCorrectionResponse> Corrections,
    bool FinancialReviewRequired, FinancialCorrectionReviewResponse? FinancialReview)
{
    public IReadOnlyList<FinancialCorrectionReviewResponse> PreviousFinancialReviews { get; init; } = [];
}
