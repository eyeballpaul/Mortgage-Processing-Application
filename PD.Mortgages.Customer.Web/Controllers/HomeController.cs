using System.Diagnostics;
using Microsoft.AspNetCore.Mvc;
using PD.Mortgages.Abstractions.Services;
using PD.Mortgages.Customer.Web.Models;
using PD.Mortgages.Customer.Web.Services;

namespace PD.Mortgages.Customer.Web.Controllers;

public sealed class HomeController(IMortgageApplicationService applicationService, IWizardSession wizardSession) : Controller
{
    [ResponseCache(Duration = 0, Location = ResponseCacheLocation.None, NoStore = true)]
    public async Task<IActionResult> Index(CancellationToken cancellationToken)
    {
        if (TempData["SubmissionRecovered"] is true)
            return RedirectToAction("Submitted", "Wizard");
        if (wizardSession.CurrentApplicationId is Guid id)
        {
            try
            {
                if (wizardSession.PendingSubmissionKey is Guid key &&
                    await applicationService.GetSubmissionReceiptAsync(id, key, cancellationToken) is not null)
                {
                    wizardSession.CompleteSubmission(id, key);
                    return RedirectToAction("Submitted", "Wizard");
                }
                await applicationService.GetAsync(id, cancellationToken);
            }
            catch (UnauthorizedAccessException) when (User.Identity?.IsAuthenticated == true)
            {
                return RedirectToAction("Link", "Account", new { returnUrl = Url.Action("Resume", "Wizard") });
            }
            catch (Exception exception) when (exception is KeyNotFoundException or UnauthorizedAccessException)
            {
                wizardSession.Clear();
            }
            catch (HttpRequestException)
            {
                TempData["Notice"] = "We couldn’t check your saved application because the service is temporarily unavailable. Please try again later.";
            }
        }

        return View();
    }

    [ResponseCache(Duration = 0, Location = ResponseCacheLocation.None, NoStore = true)]
    public IActionResult Error() => View(new ErrorViewModel { RequestId = Activity.Current?.Id ?? HttpContext.TraceIdentifier });
}
