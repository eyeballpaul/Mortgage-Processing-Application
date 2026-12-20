using PD.Mortgages.Abstractions.Models;

namespace PD.Mortgages.Staff.Web.Models;

public sealed record StaffWizardProgress(
    bool Property,
    bool Applicant,
    bool Finances,
    bool Consent,
    bool Decision,
    bool Mortgage)
{
    public static StaffWizardProgress FromApplication(MortgageApplicationDto application) => new(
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

    public int FirstIncompleteStep =>
        !Property ? 1 : !Applicant ? 2 : !Finances ? 3 : !Consent ? 4 :
        !Decision ? 5 : !Mortgage ? 6 : 8;

    public bool IsComplete(int step) => step switch
    {
        1 => Property,
        2 => Applicant,
        3 => Finances,
        4 => Consent,
        5 => Decision,
        6 => Decision && Mortgage,
        _ => false
    };
}
