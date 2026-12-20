using PD.Mortgages.Abstractions.Security;
using PD.Mortgages.Abstractions.Models;

namespace PD.Mortgages.Abstractions.Services;

public interface ICustomerAccountService
{
    Task TransferAsync(Guid applicationId, CancellationToken cancellationToken = default);
    Task<IReadOnlyList<MortgageApplicationDto>> ListAsync(CancellationToken cancellationToken = default);
}
