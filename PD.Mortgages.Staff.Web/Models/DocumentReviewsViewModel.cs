using PD.Mortgages.Application.Models;

namespace PD.Mortgages.Staff.Web.Models;

public sealed record DocumentReviewsViewModel(
    MortgageApplicationDto Application,
    MortgageDocumentReviewsDto DocumentReviews);
