using PD.Mortgages.Application.Models;

namespace PD.Mortgages.Application.Services;

public interface ICustomerAccountService
{
    Task TransferAsync(Guid applicationId, CancellationToken cancellationToken = default);
    Task<IReadOnlyList<MortgageApplicationDto>> ListAsync(CancellationToken cancellationToken = default);
}
