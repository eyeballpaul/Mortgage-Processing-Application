using PD.Mortgages.Abstractions.Security;
using PD.Mortgages.Abstractions.Services;
namespace PD.Mortgages.Abstractions.Models;

public sealed record MortgageProductDto(
    string Id,
    string Name,
    decimal InterestRate,
    decimal Fee,
    decimal Aprc,
    int FixedTermYears,
    int MaximumLoanToValue,
    string CatalogVersion = "1");
