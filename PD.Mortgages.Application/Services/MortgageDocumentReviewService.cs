using PD.Mortgages.Domain.Types;
using PD.Mortgages.Abstractions.Services;
using PD.Mortgages.Abstractions.Models;
using PD.Mortgages.Abstractions.Security;
using PD.Mortgages.Application.Security;
using PD.Mortgages.Domain.Entities;
using PD.Mortgages.Domain.Repositories;
using PD.Mortgages.Domain.Types.Enums;

namespace PD.Mortgages.Application.Services;

public sealed class MortgageDocumentReviewService(
    IMortgageApplicationRepository repository,
    IMortgageDraftLifecycle draftLifecycle,
    IApplicationActor actor) : IMortgageDocumentReviewService
{
    public async Task<MortgageDocumentReviewsDto> GetReviewsAsync(Guid applicationId, CancellationToken cancellationToken = default)
    {
        var application = await GetApplicationAsync(applicationId, cancellationToken);
        return new MortgageDocumentReviewsDto(application.Version, application.Documents
            .Where(document => document.Review is not null)
            .Select(document => new MortgageDocumentReviewDto(document.Id, document.Review!.Type,
                document.Review.Values, document.Review.VerifiedBy, document.Review.VerifiedAtUtc)
            {
                VerifiedByName = document.Review.VerifiedByName,
                Analysis = document.Review.Analysis is { } analysis
                    ? new DocumentAnalysisMetadataDto(analysis.ClassifierId, analysis.Confidence, analysis.AnalyzedAtUtc)
                    : null
            })
            .ToList());
    }

    public Task SetReviewAsync(Guid applicationId, Guid documentId, MortgageDocumentType type,
        IReadOnlyDictionary<string, string> values, long expectedVersion, CancellationToken cancellationToken = default) =>
        ChangeAsync(applicationId, expectedVersion, application => application.SetDocumentReview(documentId, type, values),
            "Document review updated", cancellationToken);

    public Task SetVerificationAsync(Guid applicationId, Guid documentId, bool verified,
        long expectedVersion, CancellationToken cancellationToken = default) =>
        ChangeAsync(applicationId, expectedVersion, application => application.SetDocumentVerification(documentId, verified, actor.SubjectId!, actor.DisplayName),
            verified ? "Document verified" : "Document verification removed", cancellationToken);

    private async Task ChangeAsync(Guid applicationId, long expectedVersion, Action<MortgageApplication> change,
        string action, CancellationToken cancellationToken)
    {
        var application = await GetApplicationAsync(applicationId, cancellationToken);
        if (application.Version != expectedVersion)
            throw new MortgageConcurrencyException();
        change(application);
        application.RecordAudit(actor.SubjectId!, action, actor.DisplayName);
        await repository.UpdateAsync(application, cancellationToken);
    }

    private async Task<MortgageApplication> GetApplicationAsync(Guid applicationId, CancellationToken cancellationToken)
    {
        if (!actor.IsAuthenticated || !actor.IsStaff || string.IsNullOrWhiteSpace(actor.SubjectId))
            throw new UnauthorizedAccessException("An authenticated staff member is required.");
        var application = await repository.GetByIdAsync(applicationId, cancellationToken)
            ?? throw new KeyNotFoundException("The application was not found.");
        StaffApplicationAccess.EnsureVisible(application);
        if (application.Status == ApplicationStatus.InProgress &&
            !await draftLifecycle.TouchActivityAsync(application.Id, cancellationToken))
            throw new MortgageConcurrencyException();
        return application;
    }
}
