using PD.Mortgages.Abstractions.Security;
using PD.Mortgages.Abstractions.Models;
using PD.Mortgages.Domain.Types.Enums;

namespace PD.Mortgages.Abstractions.Services;

public interface IMortgageDocumentReviewService
{
    Task<MortgageDocumentReviewsDto> GetReviewsAsync(Guid applicationId, CancellationToken cancellationToken = default);
    Task SetReviewAsync(Guid applicationId, Guid documentId, MortgageDocumentType type,
        IReadOnlyDictionary<string, string> values, long expectedVersion, CancellationToken cancellationToken = default);
    Task SetVerificationAsync(Guid applicationId, Guid documentId, bool verified,
        long expectedVersion, CancellationToken cancellationToken = default);
}
