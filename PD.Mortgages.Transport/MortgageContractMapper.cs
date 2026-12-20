using PD.Mortgages.Abstractions.Models;
using PD.Mortgages.Contracts;
using PD.Mortgages.Domain.Types.Enums;

namespace PD.Mortgages.Transport;

public static class MortgageContractMapper
{
    public static DocumentTypeContract ToContract(MortgageDocumentType value) => value switch
    {
        MortgageDocumentType.Unclassified => DocumentTypeContract.Unclassified,
        MortgageDocumentType.ProofOfAddress => DocumentTypeContract.ProofOfAddress,
        MortgageDocumentType.ProofOfIncome => DocumentTypeContract.ProofOfIncome,
        MortgageDocumentType.ProofOfIdentity => DocumentTypeContract.ProofOfIdentity,
        _ => throw new ArgumentOutOfRangeException(nameof(value))
    };

    public static MortgageDocumentType ToApplication(DocumentTypeContract value) => value switch
    {
        DocumentTypeContract.Unclassified => MortgageDocumentType.Unclassified,
        DocumentTypeContract.ProofOfAddress => MortgageDocumentType.ProofOfAddress,
        DocumentTypeContract.ProofOfIncome => MortgageDocumentType.ProofOfIncome,
        DocumentTypeContract.ProofOfIdentity => MortgageDocumentType.ProofOfIdentity,
        _ => throw new ArgumentOutOfRangeException(nameof(value))
    };

    public static DocumentReviewsResponse ToContract(MortgageDocumentReviewsDto value) => new(value.ApplicationVersion,
        value.Reviews.Select(review => new DocumentReviewResponse(review.DocumentId, ToContract(review.Type),
            review.Values, review.VerifiedBy, review.VerifiedAtUtc)
        {
            VerifiedByName = review.VerifiedByName,
            Analysis = review.Analysis is { } analysis
                ? new DocumentAnalysisMetadataResponse(analysis.ClassifierId, analysis.Confidence, analysis.AnalyzedAtUtc)
                : null
        }).ToList());

    public static MortgageDocumentReviewsDto ToApplication(DocumentReviewsResponse value) => new(value.ApplicationVersion,
        value.Reviews.Select(review => new MortgageDocumentReviewDto(review.DocumentId, ToApplication(review.Type),
            review.Values, review.VerifiedBy, review.VerifiedAtUtc)
        {
            VerifiedByName = review.VerifiedByName,
            Analysis = review.Analysis is { } analysis
                ? new DocumentAnalysisMetadataDto(analysis.ClassifierId, analysis.Confidence, analysis.AnalyzedAtUtc)
                : null
        }).ToList());

    public static ApplicationStatusContract ToContract(ApplicationStatus value) => value switch
    {
        ApplicationStatus.InProgress => ApplicationStatusContract.InProgress,
        ApplicationStatus.Submitted => ApplicationStatusContract.Submitted,
        ApplicationStatus.AwaitingInformation => ApplicationStatusContract.AwaitingInformation,
        ApplicationStatus.ApprovedInPrinciple => ApplicationStatusContract.ApprovedInPrinciple,
        _ => throw new ArgumentOutOfRangeException(nameof(value))
    };

    public static ApplicationStatus ToApplication(ApplicationStatusContract value) => value switch
    {
        ApplicationStatusContract.InProgress => ApplicationStatus.InProgress,
        ApplicationStatusContract.Submitted => ApplicationStatus.Submitted,
        ApplicationStatusContract.AwaitingInformation => ApplicationStatus.AwaitingInformation,
        ApplicationStatusContract.ApprovedInPrinciple => ApplicationStatus.ApprovedInPrinciple,
        _ => throw new ArgumentOutOfRangeException(nameof(value))
    };

    public static EmploymentTypeContract ToContract(EmploymentType value) => value switch
    {
        EmploymentType.Employed => EmploymentTypeContract.Employed,
        EmploymentType.SelfEmployed => EmploymentTypeContract.SelfEmployed,
        EmploymentType.Retired => EmploymentTypeContract.Retired,
        EmploymentType.Other => EmploymentTypeContract.Other,
        _ => throw new ArgumentOutOfRangeException(nameof(value))
    };

    public static EmploymentType ToApplication(EmploymentTypeContract value) => value switch
    {
        EmploymentTypeContract.Employed => EmploymentType.Employed,
        EmploymentTypeContract.SelfEmployed => EmploymentType.SelfEmployed,
        EmploymentTypeContract.Retired => EmploymentType.Retired,
        EmploymentTypeContract.Other => EmploymentType.Other,
        _ => throw new ArgumentOutOfRangeException(nameof(value))
    };

    private static DecisionOutcomeContract ToContract(DecisionInPrincipleOutcome value) => value switch
    {
        DecisionInPrincipleOutcome.CreditCheckNotSelected => DecisionOutcomeContract.CreditCheckNotSelected,
        DecisionInPrincipleOutcome.WithinIndicativeRange => DecisionOutcomeContract.WithinIndicativeRange,
        DecisionInPrincipleOutcome.AboveIndicativeRange => DecisionOutcomeContract.AboveIndicativeRange,
        _ => throw new ArgumentOutOfRangeException(nameof(value))
    };

    private static DecisionInPrincipleOutcome ToApplication(DecisionOutcomeContract value) => value switch
    {
        DecisionOutcomeContract.CreditCheckNotSelected => DecisionInPrincipleOutcome.CreditCheckNotSelected,
        DecisionOutcomeContract.WithinIndicativeRange => DecisionInPrincipleOutcome.WithinIndicativeRange,
        DecisionOutcomeContract.AboveIndicativeRange => DecisionInPrincipleOutcome.AboveIndicativeRange,
        _ => throw new ArgumentOutOfRangeException(nameof(value))
    };

    public static ProductResponse ToContract(MortgageProductDto value) => new(value.Id, value.Name, value.InterestRate,
        value.Fee, value.Aprc, value.FixedTermYears, value.MaximumLoanToValue, value.CatalogVersion);
    public static MortgageProductDto ToApplication(ProductResponse value) => new(value.Id, value.Name, value.InterestRate,
        value.Fee, value.Aprc, value.FixedTermYears, value.MaximumLoanToValue, value.CatalogVersion);
    public static ReceiptResponse ToContract(SubmissionReceiptDto value) => new(value.Reference, value.SubmittedAt);
    public static SubmissionReceiptDto ToApplication(ReceiptResponse value) => new(value.Reference, value.SubmittedAt);

    public static ApplicationResponse ToContract(MortgageApplicationDto value) => new(
        value.Id, value.CreatedAtUtc, value.UpdatedAtUtc, ToContract(value.Status), value.FirstName, value.LastName,
        value.Email, value.PhoneNumber, value.PropertyValue, value.Deposit, value.AnnualIncome, value.MonthlyCommitments,
        value.EmploymentType is { } employment ? ToContract(employment) : null, value.CreditCheckConsent,
        value.ConsentsRecorded,
        value.DecisionInPrinciple is { } decision ? new DecisionResponse(ToContract(decision.Outcome),
            decision.RequestedLoanAmount, decision.IndicativeMaximumBorrowing, decision.AssessedAtUtc) : null,
        value.SelectedProductId, value.Documents.Select(document => new DocumentResponse(document.Id, document.FileName,
            document.SizeInBytes, document.UploadedAtUtc)
        {
            ClassifiedType = document.ClassifiedType is { } type ? ToContract(type) : null,
            IsVerified = document.IsVerified
        }).ToList(), value.CreatedByEmployeeId, value.Version,
        value.SelectedProduct is { } product ? ToContract(product) : null)
        {
            CreatedByEmployeeName = value.CreatedByEmployeeName,
            LastCorrectedAt = value.LastCorrectedAt,
            FinancialCorrectionReviewRequired = value.FinancialCorrectionReviewRequired,
            FinancialCorrectionFollowUpRequired = value.FinancialCorrectionFollowUpRequired
        };

    public static MortgageApplicationDto ToApplication(ApplicationResponse value) => new(
        value.Id, value.CreatedAtUtc, value.UpdatedAtUtc, ToApplication(value.Status), value.FirstName, value.LastName,
        value.Email, value.PhoneNumber, value.PropertyValue, value.Deposit, value.AnnualIncome, value.MonthlyCommitments,
        value.EmploymentType is { } employment ? ToApplication(employment) : null, value.CreditCheckConsent,
        value.ConsentsRecorded,
        value.DecisionInPrinciple is { } decision ? new DecisionInPrincipleDto(ToApplication(decision.Outcome),
            decision.RequestedLoanAmount, decision.IndicativeMaximumBorrowing, decision.AssessedAtUtc) : null,
        value.SelectedProductId, value.Documents.Select(document => new MortgageDocumentDto(document.Id, document.FileName,
            document.SizeInBytes, document.UploadedAtUtc)
        {
            ClassifiedType = document.ClassifiedType is { } type ? ToApplication(type) : null,
            IsVerified = document.IsVerified
        }).ToList(), value.CreatedByEmployeeId, value.Version,
        value.SelectedProduct is { } product ? ToApplication(product) : null)
        {
            CreatedByEmployeeName = value.CreatedByEmployeeName,
            LastCorrectedAt = value.LastCorrectedAt,
            FinancialCorrectionReviewRequired = value.FinancialCorrectionReviewRequired,
            FinancialCorrectionFollowUpRequired = value.FinancialCorrectionFollowUpRequired
        };

    public static CorrectionValuesContract ToContract(ApplicationCorrectionValuesDto value) => new(
        value.FirstName, value.LastName, value.Email, value.PhoneNumber, value.PropertyValue, value.Deposit,
        value.AnnualIncome, value.MonthlyCommitments, ToContract(value.EmploymentType));

    public static ApplicationCorrectionValuesDto ToApplication(CorrectionValuesContract value) => new(
        value.FirstName, value.LastName, value.Email, value.PhoneNumber, value.PropertyValue, value.Deposit,
        value.AnnualIncome, value.MonthlyCommitments, ToApplication(value.EmploymentType));

    public static ApplicationCorrectionHistoryResponse ToContract(ApplicationCorrectionHistoryDto value) => new(
        value.Version,
        value.Corrections.Select(correction => new ApplicationCorrectionResponse(correction.Id, correction.CorrectedAt,
            correction.StaffId, correction.StaffName, correction.Reason, ToContract(correction.Before),
            ToContract(correction.After), correction.FinancialDetailsChanged)).ToList(),
        value.FinancialReviewRequired,
        value.FinancialReview is { } review ? new FinancialCorrectionReviewResponse(review.CorrectionId,
            new DecisionResponse(ToContract(review.Decision.Outcome), review.Decision.RequestedLoanAmount,
                review.Decision.IndicativeMaximumBorrowing, review.Decision.AssessedAtUtc),
            review.ProductEligible, review.CurrentProduct is null ? null : ToContract(review.CurrentProduct),
            review.AssessedAt, review.AssessedBy, review.AssessedByName, review.ConfirmedAt,
            review.ConfirmedBy, review.ConfirmedByName) : null)
    {
        PreviousFinancialReviews = value.PreviousFinancialReviews.Select(ToReviewContract).ToList()
    };

    public static ApplicationCorrectionHistoryDto ToApplication(ApplicationCorrectionHistoryResponse value) => new(
        value.Version,
        value.Corrections.Select(correction => new ApplicationCorrectionDto(correction.Id, correction.CorrectedAt,
            correction.StaffId, correction.StaffName, correction.Reason, ToApplication(correction.Before),
            ToApplication(correction.After), correction.FinancialDetailsChanged)).ToList(),
        value.FinancialReviewRequired,
        value.FinancialReview is { } review ? new FinancialCorrectionReviewDto(review.CorrectionId,
            new DecisionInPrincipleDto(ToApplication(review.Decision.Outcome), review.Decision.RequestedLoanAmount,
                review.Decision.IndicativeMaximumBorrowing, review.Decision.AssessedAtUtc),
            review.ProductEligible, review.CurrentProduct is null ? null : ToApplication(review.CurrentProduct),
            review.AssessedAt, review.AssessedBy, review.AssessedByName, review.ConfirmedAt,
            review.ConfirmedBy, review.ConfirmedByName) : null)
    {
        PreviousFinancialReviews = value.PreviousFinancialReviews.Select(ToReviewApplication).ToList()
    };

    private static FinancialCorrectionReviewResponse ToReviewContract(FinancialCorrectionReviewDto review) => new(
        review.CorrectionId, new DecisionResponse(ToContract(review.Decision.Outcome), review.Decision.RequestedLoanAmount,
            review.Decision.IndicativeMaximumBorrowing, review.Decision.AssessedAtUtc),
        review.ProductEligible, review.CurrentProduct is null ? null : ToContract(review.CurrentProduct),
        review.AssessedAt, review.AssessedBy, review.AssessedByName, review.ConfirmedAt, review.ConfirmedBy, review.ConfirmedByName);

    private static FinancialCorrectionReviewDto ToReviewApplication(FinancialCorrectionReviewResponse review) => new(
        review.CorrectionId, new DecisionInPrincipleDto(ToApplication(review.Decision.Outcome), review.Decision.RequestedLoanAmount,
            review.Decision.IndicativeMaximumBorrowing, review.Decision.AssessedAtUtc),
        review.ProductEligible, review.CurrentProduct is null ? null : ToApplication(review.CurrentProduct),
        review.AssessedAt, review.AssessedBy, review.AssessedByName, review.ConfirmedAt, review.ConfirmedBy, review.ConfirmedByName);

    public static ApplicationPageResponse ToContract(MortgageApplicationSearchPageDto value) => new(
        value.Applications.Select(ToContract).ToList(), value.TotalCount, value.Page, value.PageSize);
    public static MortgageApplicationSearchPageDto ToApplication(ApplicationPageResponse value) => new(
        value.Applications.Select(ToApplication).ToList(), value.TotalCount, value.Page, value.PageSize);
    public static AuditPageResponse ToContract(MortgageApplicationAuditPageDto value) => new(
        value.Events.Select(entry => new AuditEntryResponse(entry.RecordedAtUtc, entry.ActorId, entry.Action) { ActorDisplayName = entry.ActorDisplayName }).ToList(),
        value.TotalCount, value.Page, value.PageSize, value.TotalPages);
    public static MortgageApplicationAuditPageDto ToApplication(AuditPageResponse value) => new(
        value.Events.Select(entry => new MortgageApplicationAuditEntryDto(entry.RecordedAtUtc, entry.ActorId, entry.Action) { ActorDisplayName = entry.ActorDisplayName }).ToList(),
        value.TotalCount, value.Page, value.PageSize, value.TotalPages);
}
