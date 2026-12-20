using PD.Mortgages.Abstractions.Models;

namespace PD.Mortgages.Customer.Web.Models;

public sealed class ReviewViewModel
{
    public MortgageApplicationDto Application { get; set; } = default!;
    public MortgageProductDto? Product { get; set; }
    public decimal? EstimatedMonthlyPayment { get; set; }
}
