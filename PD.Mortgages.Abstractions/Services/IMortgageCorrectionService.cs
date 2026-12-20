using PD.Mortgages.Abstractions.Security;
using PD.Mortgages.Abstractions.Models;

namespace PD.Mortgages.Abstractions.Services;

public interface IMortgageCorrectionService
{
    Task<ApplicationCorrectionHistoryDto> GetCorrectionsAsync(Guid id, CancellationToken cancellationToken = default);
    Task CorrectAsync(Guid id, ApplicationCorrectionValuesDto values, string reason, long expectedVersion, CancellationToken cancellationToken = default);
    Task ReassessAsync(Guid id, long expectedVersion, CancellationToken cancellationToken = default);
    Task ConfirmReviewAsync(Guid id, long expectedVersion, CancellationToken cancellationToken = default);
}
