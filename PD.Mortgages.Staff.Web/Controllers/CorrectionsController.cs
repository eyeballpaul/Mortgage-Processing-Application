using PD.Mortgages.Domain.Types;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.ModelBinding;
using PD.Mortgages.Abstractions.Models;
using PD.Mortgages.Abstractions.Services;
using PD.Mortgages.Domain.Types.Enums;
using PD.Mortgages.Staff.Web.Models;

namespace PD.Mortgages.Staff.Web.Controllers;

[Route("applications/{id:guid}/corrections")]
[StaffConcurrencyFilter]
public sealed class CorrectionsController(
    IMortgageApplicationService applications, IMortgageCorrectionService corrections) : Controller
{
    [HttpGet]
    public async Task<IActionResult> Index(Guid id, CancellationToken cancellationToken)
    {
        var (application, history) = await LoadAsync(id, cancellationToken);
        return View(new StaffCorrectionViewModel
        {
            Id = id, ExpectedVersion = application.Version,
            FirstName = application.FirstName ?? "", LastName = application.LastName ?? "",
            Email = application.Email ?? "", PhoneNumber = application.PhoneNumber ?? "",
            PropertyValue = application.PropertyValue, Deposit = application.Deposit,
            AnnualIncome = application.AnnualIncome, MonthlyCommitments = application.MonthlyCommitments,
            EmploymentType = application.EmploymentType, Application = application, History = history
        });
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> Save(Guid id, StaffCorrectionViewModel model, CancellationToken cancellationToken)
    {
        if (id != model.Id) return BadRequest();
        if (ModelState.IsValid)
        {
            try
            {
                await corrections.CorrectAsync(id, new(model.FirstName, model.LastName, model.Email, model.PhoneNumber,
                    model.PropertyValue!.Value, model.Deposit!.Value, model.AnnualIncome!.Value,
                    model.MonthlyCommitments!.Value, model.EmploymentType!.Value),
                    model.Reason, model.ExpectedVersion, cancellationToken);
                TempData["Notice"] = "Correction saved. The original submission remains in the correction history.";
                return RedirectToAction(nameof(Index), new { id });
            }
            catch (ArgumentException exception)
            {
                ModelState.AddModelError(string.Empty, exception.Message);
            }
        }

        var (application, history) = await LoadAsync(id, cancellationToken);
        if (application.Version != model.ExpectedVersion)
            throw new MortgageConcurrencyException();
        model.Application = application;
        model.History = history;
        return View(nameof(Index), model);
    }

    [HttpPost("reassess")]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> Reassess(Guid id, [BindRequired] long expectedVersion, CancellationToken cancellationToken)
    {
        if (!ModelState.IsValid || expectedVersion < 0) return BadRequest();
        await corrections.ReassessAsync(id, expectedVersion, cancellationToken);
        TempData["Notice"] = "Assessment complete. Review and confirm the result below.";
        return RedirectToAction(nameof(Index), new { id });
    }

    [HttpPost("confirm")]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> Confirm(Guid id, [BindRequired] long expectedVersion, CancellationToken cancellationToken)
    {
        if (!ModelState.IsValid || expectedVersion < 0) return BadRequest();
        await corrections.ConfirmReviewAsync(id, expectedVersion, cancellationToken);
        TempData["Notice"] = "Financial correction review confirmed.";
        return RedirectToAction(nameof(Index), new { id });
    }

    private async Task<(MortgageApplicationDto, ApplicationCorrectionHistoryDto)> LoadAsync(Guid id, CancellationToken cancellationToken)
    {
        var application = await applications.GetForStaffAsync(id, cancellationToken);
        if (application.Status is not (ApplicationStatus.Submitted or ApplicationStatus.AwaitingInformation))
            throw new InvalidOperationException("Only submitted applications awaiting review can be corrected.");
        var history = await corrections.GetCorrectionsAsync(id, cancellationToken);
        if (application.Version != history.Version) throw new MortgageConcurrencyException();
        return (application, history);
    }
}
