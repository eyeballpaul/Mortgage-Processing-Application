using PD.Mortgages.Application.Models;

namespace PD.Mortgages.Application.Services;

public interface IMortgageCorrectionService
{
    Task<ApplicationCorrectionHistoryDto> GetCorrectionsAsync(Guid id, CancellationToken cancellationToken = default);
    Task CorrectAsync(Guid id, ApplicationCorrectionValuesDto values, string reason, long expectedVersion, CancellationToken cancellationToken = default);
    Task ReassessAsync(Guid id, long expectedVersion, CancellationToken cancellationToken = default);
    Task ConfirmReviewAsync(Guid id, long expectedVersion, CancellationToken cancellationToken = default);
}
