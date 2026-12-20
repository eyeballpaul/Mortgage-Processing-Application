using PD.Mortgages.Abstractions.Models;

namespace PD.Mortgages.Staff.Web.Models;

public sealed record DocumentReviewsViewModel(
    MortgageApplicationDto Application,
    MortgageDocumentReviewsDto DocumentReviews);
