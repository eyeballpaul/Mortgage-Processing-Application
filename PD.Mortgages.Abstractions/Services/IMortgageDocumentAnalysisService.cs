using PD.Mortgages.Abstractions.Models;
using PD.Mortgages.Abstractions.Security;
namespace PD.Mortgages.Abstractions.Services;

public interface IMortgageDocumentAnalysisService
{
    Task AnalyzeAsync(Guid applicationId, Guid documentId, long expectedVersion, CancellationToken cancellationToken = default);
}
