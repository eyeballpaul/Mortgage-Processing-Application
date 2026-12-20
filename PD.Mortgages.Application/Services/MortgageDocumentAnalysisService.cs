using PD.Mortgages.Abstractions.Models;
using PD.Mortgages.Abstractions.Services;
using PD.Mortgages.Abstractions.Security;
using PD.Mortgages.Application.Security;
using PD.Mortgages.Domain.Repositories;
using PD.Mortgages.Domain.Types.Enums;

namespace PD.Mortgages.Application.Services;

public sealed class MortgageDocumentAnalysisService(
    IMortgageApplicationRepository repository,
    IMortgageApplicationAuditRepository auditRepository,
    IMortgageDraftLifecycle draftLifecycle,
    IMortgageDocumentStorage storage,
    IApplicationActor actor,
    IDocumentAnalysisEngine engine) : IMortgageDocumentAnalysisService
{
    public async Task AnalyzeAsync(Guid applicationId, Guid documentId, long expectedVersion, CancellationToken cancellationToken = default)
    {
        if (!actor.IsAuthenticated || !actor.IsStaff || string.IsNullOrWhiteSpace(actor.SubjectId))
            throw new UnauthorizedAccessException("An authenticated staff member is required.");
        var application = await repository.GetByIdAsync(applicationId, cancellationToken)
            ?? throw new KeyNotFoundException("The application was not found.");
        StaffApplicationAccess.EnsureVisible(application);
        if (application.Status == ApplicationStatus.InProgress &&
            !await draftLifecycle.TouchActivityAsync(application.Id, cancellationToken))
            throw new MortgageConcurrencyException();
        if (application.Version != expectedVersion)
            throw new MortgageConcurrencyException();
        var document = application.Documents.SingleOrDefault(item => item.Id == documentId)
            ?? throw new KeyNotFoundException("The document was not found.");
        var contents = await storage.GetAsync(applicationId, documentId, cancellationToken)
            ?? throw new KeyNotFoundException("The document content was not found.");
        var result = await engine.AnalyzeAsync(document.FileName, contents, cancellationToken);

        if (application.AuditTrail.Count > 0)
        {
            await auditRepository.AppendLegacyAsync(application.Id, application.AuditTrail.ToList(), cancellationToken);
            application.ClearAuditTrail();
        }
        application.SetDocumentAnalysis(documentId, result.Type, result.Values, result.ClassifierId, result.Confidence);
        application.RecordAudit(actor.SubjectId, "Document analysed");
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
}
