using PD.Mortgages.Domain.Entities;

namespace PD.Mortgages.Domain.Repositories;

public interface IMortgageCustomerAccountsRepository
{
    Task<IReadOnlyList<MortgageApplication>> FindByOwnerAsync(string ownerId, CancellationToken cancellationToken = default);
    Task<MortgageApplicationSearchResult> SearchStaffVisibleAsync(
        string? search, PD.Mortgages.Domain.Types.Enums.ApplicationStatus? status,
        int page, int pageSize, CancellationToken cancellationToken = default);
}
