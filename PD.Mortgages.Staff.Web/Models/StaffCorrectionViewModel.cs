using System.ComponentModel.DataAnnotations;
using Microsoft.AspNetCore.Mvc.ModelBinding;
using Microsoft.AspNetCore.Mvc.ModelBinding.Validation;
using PD.Mortgages.Abstractions.Models;
using PD.Mortgages.Domain.Types.Enums;

namespace PD.Mortgages.Staff.Web.Models;

public sealed class StaffCorrectionViewModel : IValidatableObject
{
    public Guid Id { get; set; }
    [BindRequired, Range(0, long.MaxValue)]
    public long ExpectedVersion { get; set; }
    [Required, StringLength(60, MinimumLength = 2)]
    [Display(Name = "First name")]
    public string FirstName { get; set; } = "";
    [Required, StringLength(60, MinimumLength = 2)]
    [Display(Name = "Last name")]
    public string LastName { get; set; } = "";
    [Required, EmailAddress, StringLength(254)]
    [Display(Name = "Email address")]
    public string Email { get; set; } = "";
    [Required, Phone, StringLength(30)]
    [Display(Name = "Phone number")]
    public string PhoneNumber { get; set; } = "";
    [Required, Range(50000, 5000000)]
    [Display(Name = "Property value")]
    public decimal? PropertyValue { get; set; }
    [Required, Range(0, 5000000)]
    [Display(Name = "Deposit")]
    public decimal? Deposit { get; set; }
    [Required, Range(10000, 10000000)]
    [Display(Name = "Annual household income")]
    public decimal? AnnualIncome { get; set; }
    [Required, Range(0, 100000)]
    [Display(Name = "Monthly commitments")]
    public decimal? MonthlyCommitments { get; set; }
    [Required]
    [Display(Name = "Employment status")]
    public EmploymentType? EmploymentType { get; set; }
    [Required, StringLength(500)]
    [Display(Name = "Reason for correction")]
    public string Reason { get; set; } = "";

    [BindNever, ValidateNever]
    public MortgageApplicationDto Application { get; set; } = null!;
    [BindNever, ValidateNever]
    public ApplicationCorrectionHistoryDto History { get; set; } = null!;

    public IEnumerable<ValidationResult> Validate(ValidationContext validationContext)
    {
        if (PropertyValue.HasValue && Deposit.HasValue && Deposit >= PropertyValue)
            yield return new ValidationResult("The deposit must be less than the property value.", [nameof(Deposit)]);
        if (EmploymentType is { } employment && !Enum.IsDefined(employment))
            yield return new ValidationResult("Select a valid employment status.", [nameof(EmploymentType)]);
    }
}
