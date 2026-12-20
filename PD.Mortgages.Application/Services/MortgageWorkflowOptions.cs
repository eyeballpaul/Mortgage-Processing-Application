using PD.Mortgages.Abstractions.Models;
using PD.Mortgages.Abstractions.Security;
using PD.Mortgages.Abstractions.Services;
namespace PD.Mortgages.Application.Services;

public sealed class MortgageWorkflowOptions
{
    public const string SectionName = "MortgageWorkflow";

    public string ConsentTermsVersion { get; set; } = "1";
}
