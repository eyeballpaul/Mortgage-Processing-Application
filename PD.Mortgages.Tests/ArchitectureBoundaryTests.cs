using PD.Mortgages.Transport;
using PD.Mortgages.Abstractions.Services;
using PD.Mortgages.Application.Services;
using PD.Mortgages.Client;
using PD.Mortgages.Staff.Web.Controllers;
using PD.Mortgages.Customer.Web.Controllers;

namespace PD.Mortgages.Tests;

public sealed class ArchitectureBoundaryTests
{
    [Fact]
    public void WebAndClientAssembliesDoNotReferenceMortgageImplementations()
    {
        var assemblies = new[]
        {
            typeof(HomeController).Assembly,
            typeof(ApplicationsController).Assembly,
            typeof(MortgageApiClient).Assembly,
            typeof(IMortgageApplicationService).Assembly,
            typeof(PD.Mortgages.Transport.MortgageContractMapper).Assembly
        };
        var forbidden = new[] { "PD.Mortgages.Application", "PD.Mortgages.Domain", "PD.Mortgages.Infrastructure" };

        foreach (var assembly in assemblies)
            Assert.DoesNotContain(assembly.GetReferencedAssemblies(), reference => forbidden.Contains(reference.Name));
    }
}
