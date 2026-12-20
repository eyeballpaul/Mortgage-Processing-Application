using PD.Mortgages.Abstractions.Models;

namespace PD.Mortgages.Customer.Web.Models;

public sealed record WizardProgressState(
    bool Plans,
    bool AboutYou,
    bool Finances,
    bool CreditCheck,
    bool Decision,
    bool Mortgage)
{
    public static WizardProgressState FromApplication(MortgageApplicationDto application) => new(
        application.PropertyValue is not null && application.Deposit is not null,
        !string.IsNullOrWhiteSpace(application.FirstName) &&
            !string.IsNullOrWhiteSpace(application.LastName) &&
            !string.IsNullOrWhiteSpace(application.Email) &&
            !string.IsNullOrWhiteSpace(application.PhoneNumber),
        application.AnnualIncome is not null && application.MonthlyCommitments is not null &&
            application.EmploymentType is not null,
        application.ConsentsRecorded,
        application.DecisionInPrinciple is not null,
        application.SelectedProductId is not null);
}
