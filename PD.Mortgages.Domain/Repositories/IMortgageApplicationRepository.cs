using PD.Mortgages.Domain.Entities;
using PD.Mortgages.Domain.Types.Enums;

namespace PD.Mortgages.Domain.Repositories;

public interface IMortgageApplicationRepository
{
    Task<MortgageApplication?> GetByIdAsync(Guid id, CancellationToken cancellationToken = default);
    Task<MortgageApplicationSearchResult> SearchAsync(
        string? search,
        ApplicationStatus? status,
        int page,
        int pageSize,
        CancellationToken cancellationToken = default);

    /// <summary>
    /// Stores a new aggregate together with its pending audit entries and pending events, then marks it persisted.
    /// </summary>
    Task AddAsync(MortgageApplication application, CancellationToken cancellationToken = default);

    /// <summary>
    /// Stores an existing aggregate together with its pending audit entries and pending events, moving any legacy
    /// snapshot audit entries to the audit store, then marks it persisted. Throws
    /// <see cref="Types.MortgageConcurrencyException"/> when the stored version no longer matches
    /// <see cref="MortgageApplication.PersistedVersion"/>.
    /// </summary>
    Task UpdateAsync(MortgageApplication application, CancellationToken cancellationToken = default);

    Task DeleteAsync(Guid id, CancellationToken cancellationToken = default);
}
