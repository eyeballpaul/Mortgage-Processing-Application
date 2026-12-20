using PD.Mortgages.Domain.Entities;
using PD.Mortgages.Domain.Types.Enums;

namespace PD.Mortgages.Infrastructure.Persistence;

public sealed record MortgageApplicationSnapshot(
    Guid Id,
    long Version,
    string? OwnerId,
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
    DecisionInPrincipleResult? DecisionInPrinciple,
    string? SelectedProductId,
    SelectedMortgageProductSnapshot? SelectedProduct,
    IReadOnlyList<MortgageDocument> Documents,
    IReadOnlyList<MortgageApplicationAuditEntry> AuditTrail,
    string? CreatedByEmployeeId = null,
    IReadOnlyList<CustomerConsent>? ConsentHistory = null,
    Guid? SubmissionKey = null,
    long? SubmissionExpectedVersion = null)
{
    public string? CreatedByEmployeeName { get; init; }
    public IReadOnlyList<ApplicationCorrection> Corrections { get; init; } = [];
    public bool FinancialReviewRequired { get; init; }
    public FinancialCorrectionReview? FinancialReview { get; init; }
    public IReadOnlyList<FinancialCorrectionReview> PreviousFinancialReviews { get; init; } = [];

    public static MortgageApplicationSnapshot FromDomain(MortgageApplication application) => new(
        application.Id,
        application.Version,
        application.OwnerId,
        application.CreatedAtUtc,
        application.UpdatedAtUtc,
        application.Status,
        application.FirstName,
        application.LastName,
        application.Email,
        application.PhoneNumber,
        application.PropertyValue,
        application.Deposit,
        application.AnnualIncome,
        application.MonthlyCommitments,
        application.EmploymentType,
        application.CreditCheckConsent,
        application.ConsentsRecorded,
        application.DecisionInPrinciple,
        application.SelectedProductId,
        application.SelectedProduct,
        application.Documents.ToList(),
        [],
        application.CreatedByEmployeeId,
        application.ConsentHistory.ToList(),
        application.SubmissionKey,
        application.SubmissionExpectedVersion)
    {
        CreatedByEmployeeName = application.CreatedByEmployeeName,
        Corrections = application.Corrections.ToList(),
        FinancialReviewRequired = application.FinancialReviewRequired,
        FinancialReview = application.FinancialReview,
        PreviousFinancialReviews = application.PreviousFinancialReviews.ToList()
    };

    public MortgageApplication ToDomain(TimeProvider? clock = null)
    {
        var application = MortgageApplication.Rehydrate(
        Id,
        Version,
        OwnerId,
        CreatedAtUtc,
        UpdatedAtUtc,
        Status,
        FirstName,
        LastName,
        Email,
        PhoneNumber,
        PropertyValue,
        Deposit,
        AnnualIncome,
        MonthlyCommitments,
        EmploymentType,
        CreditCheckConsent,
        ConsentsRecorded,
        DecisionInPrinciple,
        SelectedProductId,
        SelectedProduct,
        Documents,
        AuditTrail,
        CreatedByEmployeeId,
        ConsentHistory,
        SubmissionKey,
        SubmissionExpectedVersion,
        clock);
        application.RecordCreatorDisplayName(CreatedByEmployeeName);
        application.RestoreCorrections(Corrections, FinancialReviewRequired, FinancialReview, PreviousFinancialReviews);
        return application;
    }
}
