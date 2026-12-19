namespace PD.Mortgages.Application.Security;

public interface ICustomerAccountActor : IApplicationActor
{
    string? SessionId { get; }
    string? AccountId { get; }
}
