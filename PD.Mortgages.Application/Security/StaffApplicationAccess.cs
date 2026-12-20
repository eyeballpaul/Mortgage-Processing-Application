using PD.Mortgages.Abstractions.Models;
using PD.Mortgages.Abstractions.Security;
using PD.Mortgages.Abstractions.Services;
using PD.Mortgages.Domain.Entities;
using PD.Mortgages.Domain.Types.Enums;

namespace PD.Mortgages.Application.Security;

internal static class StaffApplicationAccess
{
    public static void EnsureVisible(MortgageApplication application)
    {
        if (application.Status == ApplicationStatus.InProgress && application.CreatedByEmployeeId is null)
            throw new KeyNotFoundException("The application was not found.");
    }
}
