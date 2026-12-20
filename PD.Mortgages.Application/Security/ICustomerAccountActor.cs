using PD.Mortgages.Abstractions.Models;
using PD.Mortgages.Abstractions.Security;
using PD.Mortgages.Abstractions.Services;
namespace PD.Mortgages.Application.Security;

public interface ICustomerAccountActor : IApplicationActor
{
    string? SessionId { get; }
    string? AccountId { get; }
}
