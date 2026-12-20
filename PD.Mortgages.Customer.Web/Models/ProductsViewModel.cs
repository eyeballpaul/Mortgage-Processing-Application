using PD.Mortgages.Abstractions.Models;
using PD.Mortgages.Domain.Types.Enums;

namespace PD.Mortgages.Customer.Web.Models;

public sealed class ProductsViewModel
{
    public string? SelectedProductId { get; set; }
    public decimal LoanAmount { get; set; }
    public DecisionInPrincipleOutcome? DipOutcome { get; set; }
    public IReadOnlyList<MortgageProductDto> Products { get; set; } = [];
}
