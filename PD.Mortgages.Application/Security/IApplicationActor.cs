using PD.Mortgages.Abstractions.Models;
using PD.Mortgages.Abstractions.Security;
using PD.Mortgages.Abstractions.Services;
namespace PD.Mortgages.Application.Security;

public interface IApplicationActor
{
    string? SubjectId { get; }
    bool IsAuthenticated { get; }
    bool IsStaff { get; }
    string? DisplayName => null;
}
