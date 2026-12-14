namespace PD.Mortgages.Application.Services;

public interface IMortgageDocumentAnalysisService
{
    Task AnalyzeAsync(Guid applicationId, Guid documentId, long expectedVersion, CancellationToken cancellationToken = default);
}
