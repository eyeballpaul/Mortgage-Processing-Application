using PD.Mortgages.Abstractions.Models;
using PD.Mortgages.Abstractions.Services;
namespace PD.Mortgages.Abstractions.Security;

public sealed class ApplicationSecurityOptions
{
    public const string SectionName = "ApplicationSecurity";

    public bool RequireAuthenticatedUser { get; set; }
}
