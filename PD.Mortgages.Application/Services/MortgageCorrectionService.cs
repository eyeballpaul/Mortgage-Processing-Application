using PD.Mortgages.Abstractions.Services;
using PD.Mortgages.Abstractions.Models;
using PD.Mortgages.Abstractions.Security;
using PD.Mortgages.Application.Security;
using PD.Mortgages.Domain.Entities;
using PD.Mortgages.Domain.Repositories;

namespace PD.Mortgages.Application.Services;

public sealed class MortgageCorrectionService(
    IMortgageApplicationRepository repository,
    IMortgageApplicationAuditRepository auditRepository,
    IApplicationActor actor,
    IEligibilityClient eligibility,
    IProductCatalogClient products) : IMortgageCorrectionService
{
    public async Task<ApplicationCorrectionHistoryDto> GetCorrectionsAsync(Guid id, CancellationToken cancellationToken = default)
    {
        var application = await FindAsync(id, cancellationToken);
        return new(application.Version, application.Corrections.Select(correction => new ApplicationCorrectionDto(
            correction.Id, Utc(correction.CorrectedAtUtc), correction.StaffId, correction.StaffName,
            correction.Reason, Map(correction.Before), Map(correction.After), correction.FinancialDetailsChanged)).ToList(),
            application.FinancialReviewRequired, Map(application.FinancialReview))
        {
            PreviousFinancialReviews = application.PreviousFinancialReviews.Select(review => Map(review)!).ToList()
        };
    }

    public async Task CorrectAsync(Guid id, ApplicationCorrectionValuesDto values, string reason, long expectedVersion,
        CancellationToken cancellationToken = default)
    {
        ArgumentNullException.ThrowIfNull(values);
        var application = await FindForChangeAsync(id, expectedVersion, cancellationToken);
        application.CorrectSubmittedDetails(new(values.FirstName, values.LastName, values.Email, values.PhoneNumber,
            values.PropertyValue, values.Deposit, values.AnnualIncome, values.MonthlyCommitments, values.EmploymentType),
            reason, actor.SubjectId!, actor.DisplayName);
        var correction = application.Corrections.Last();
        var before = correction.Before;
        var after = correction.After;
        var fields = new List<string>();
        if (before.FirstName != after.FirstName) fields.Add("first name");
        if (before.LastName != after.LastName) fields.Add("last name");
        if (before.Email != after.Email) fields.Add("email");
        if (before.PhoneNumber != after.PhoneNumber) fields.Add("phone");
        if (before.PropertyValue != after.PropertyValue) fields.Add("property value");
        if (before.Deposit != after.Deposit) fields.Add("deposit");
        if (before.AnnualIncome != after.AnnualIncome) fields.Add("annual income");
        if (before.MonthlyCommitments != after.MonthlyCommitments) fields.Add("monthly commitments");
        if (before.EmploymentType != after.EmploymentType) fields.Add("employment");
        await PersistAsync(application, $"Submitted details corrected: {string.Join(", ", fields)}", cancellationToken);
    }

    public async Task ReassessAsync(Guid id, long expectedVersion, CancellationToken cancellationToken = default)
    {
        var application = await FindForChangeAsync(id, expectedVersion, cancellationToken);
        if (!application.FinancialReviewRequired)
            throw new InvalidOperationException("There is no financial correction requiring review.");
        if (application.PropertyValue is not { } property || application.Deposit is not { } deposit ||
            application.AnnualIncome is not { } income || application.SelectedProductId is not { } selectedProduct)
            throw new InvalidOperationException("The submitted application has incomplete details.");
        var decision = await eligibility.AssessAsync(property, deposit, income, application.CreditCheckConsent, cancellationToken);
        var eligible = await products.GetEligibleProductsAsync(property, deposit, cancellationToken);
        var product = eligible.SingleOrDefault(item => item.Id == selectedProduct);
        var snapshot = product is null ? null : new SelectedMortgageProductSnapshot(product.Id, product.Name,
            product.InterestRate, product.Fee, product.Aprc, product.FixedTermYears, product.MaximumLoanToValue, product.CatalogVersion);
        application.RecordFinancialCorrectionReview(decision, product is not null, snapshot, actor.SubjectId!, actor.DisplayName);
        await PersistAsync(application, "Financial correction reassessed", cancellationToken);
    }

    public async Task ConfirmReviewAsync(Guid id, long expectedVersion, CancellationToken cancellationToken = default)
    {
        var application = await FindForChangeAsync(id, expectedVersion, cancellationToken);
        application.ConfirmFinancialCorrectionReview(actor.SubjectId!, actor.DisplayName);
        await PersistAsync(application, "Financial correction review confirmed", cancellationToken);
    }

    private async Task<MortgageApplication> FindAsync(Guid id, CancellationToken cancellationToken)
    {
        if (!actor.IsAuthenticated || !actor.IsStaff || string.IsNullOrWhiteSpace(actor.SubjectId))
            throw new UnauthorizedAccessException("An authenticated staff member is required.");
        var application = await repository.GetByIdAsync(id, cancellationToken)
            ?? throw new KeyNotFoundException($"Mortgage application '{id}' was not found.");
        StaffApplicationAccess.EnsureVisible(application);
        return application;
    }

    private async Task<MortgageApplication> FindForChangeAsync(Guid id, long expectedVersion, CancellationToken cancellationToken)
    {
        var application = await FindAsync(id, cancellationToken);
        if (application.Version != expectedVersion)
            throw new MortgageConcurrencyException();
        if (application.AuditTrail.Count > 0)
        {
            await auditRepository.AppendLegacyAsync(application.Id, application.AuditTrail.ToList(), cancellationToken);
            application.ClearAuditTrail();
        }
        return application;
    }

    private async Task PersistAsync(MortgageApplication application, string action, CancellationToken cancellationToken)
    {
        application.RecordAudit(actor.SubjectId!, action);
        var audit = application.AuditTrail.Last() with { ActorDisplayName = actor.DisplayName };
        application.ClearAuditTrail();
        try
        {
            await repository.UpdateAsync(application, audit, cancellationToken);
        }
        catch (InvalidOperationException exception) when (exception.Message == MortgageConcurrencyException.ConflictMessage)
        {
            throw new MortgageConcurrencyException(exception);
        }
    }

    private static ApplicationCorrectionValuesDto Map(ApplicationCorrectionValues value) => new(
        value.FirstName, value.LastName, value.Email, value.PhoneNumber, value.PropertyValue, value.Deposit,
        value.AnnualIncome, value.MonthlyCommitments, value.EmploymentType);

    private static FinancialCorrectionReviewDto? Map(FinancialCorrectionReview? value) => value is null ? null : new(
        value.CorrectionId,
        new(value.Decision.Outcome, value.Decision.RequestedLoanAmount, value.Decision.IndicativeMaximumBorrowing, value.Decision.AssessedAtUtc),
        value.ProductEligible,
        value.CurrentProduct is null ? null : new(value.CurrentProduct.Id, value.CurrentProduct.Name, value.CurrentProduct.InterestRate,
            value.CurrentProduct.Fee, value.CurrentProduct.Aprc, value.CurrentProduct.FixedTermYears,
            value.CurrentProduct.MaximumLoanToValue, value.CurrentProduct.CatalogVersion),
        Utc(value.AssessedAtUtc), value.AssessedBy, value.AssessedByName,
        value.ConfirmedAtUtc is { } confirmed ? Utc(confirmed) : null, value.ConfirmedBy, value.ConfirmedByName);

    private static DateTimeOffset Utc(DateTime value) => new(DateTime.SpecifyKind(value, DateTimeKind.Utc));
}
