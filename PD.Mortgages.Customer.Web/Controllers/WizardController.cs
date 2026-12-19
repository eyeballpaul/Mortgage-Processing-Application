using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Filters;
using Microsoft.AspNetCore.RateLimiting;
using PD.Mortgages.Application.Models;
using PD.Mortgages.Application.Services;
using PD.Mortgages.Web.Models;
using PD.Mortgages.Web.Services;
using PD.Mortgages.Domain.Types.Enums;

namespace PD.Mortgages.Web.Controllers;

public sealed class CustomerConcurrencyFilterAttribute : ExceptionFilterAttribute
{
    public override void OnException(ExceptionContext context)
    {
        if (context.Exception is not MortgageConcurrencyException) return;
        context.ExceptionHandled = true;
        context.Result = new ContentResult
        {
            StatusCode = 409,
            ContentType = "text/html; charset=utf-8",
            Content = "This application was changed elsewhere. Your changes were not saved. <a href=\"/application/resume\">Reload the application</a> and review it before trying again."
        };
    }
}

[Route("application")]
[ResponseCache(Location = ResponseCacheLocation.None, NoStore = true)]
[CustomerConcurrencyFilter]
public sealed class WizardController(
    IMortgageApplicationService applicationService,
    IWizardSession wizardSession,
    IDocumentUploadValidator documentUploadValidator,
    WizardViewModelFactory viewModelFactory,
    ILogger<WizardController> logger) : Controller
{
    [HttpPost("start")]
    [ValidateAntiForgeryToken]
    [EnableRateLimiting("application-creation")]
    public async Task<IActionResult> Start(CancellationToken cancellationToken)
    {
        if (CurrentApplicationId() is not null)
        {
            return RedirectToAction(nameof(Resume));
        }

        var application = await applicationService.CreateAsync(cancellationToken);
        wizardSession.SetApplication(application.Id, 1);
        return RedirectToAction(nameof(Qualification));
    }

    [HttpPost("start-over")]
    [ValidateAntiForgeryToken]
    [EnableRateLimiting("application-creation")]
    public async Task<IActionResult> StartOver(long? expectedVersion, CancellationToken cancellationToken)
    {
        if (CurrentApplicationId() is Guid currentApplicationId)
        {
            await applicationService.DeleteAsync(currentApplicationId, RequireVersion(expectedVersion), cancellationToken);
        }

        var application = await applicationService.CreateAsync(cancellationToken);
        wizardSession.SetApplication(application.Id, 1);
        TempData["Notice"] = "Your previous application was deleted. You can start again below.";
        return RedirectToAction(nameof(Qualification));
    }

    [HttpGet("resume")]
    public async Task<IActionResult> Resume(CancellationToken cancellationToken)
    {
        try
        {
            if (await GetCurrentApplicationAsync(cancellationToken) is not null)
                return RedirectToStep(wizardSession.CurrentStep);
        }
        catch (HttpRequestException)
        {
            TempData["Notice"] = "We couldn’t check your saved application because the service is temporarily unavailable. Please try again later.";
            return RedirectToAction("Index", "Home");
        }

        TempData["Notice"] = "There is no saved application in this browser yet.";
        return RedirectToAction("Index", "Home");
    }

    [HttpPost("save-progress")]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> SaveProgress(int step, CancellationToken cancellationToken)
    {
        if (await GetCurrentApplicationAsync(cancellationToken) is null)
        {
            return RedirectToAction("Index", "Home");
        }

        wizardSession.SetStep(step);
        if (User.Identity?.IsAuthenticated != true)
            return RedirectToAction("Login", "Account", new
            {
                returnUrl = Url.Action(nameof(Resume)),
                linkToken = wizardSession.BeginAccountLink()
            });
        TempData["Notice"] = "Your application is saved to your account.";
        return RedirectToStep(Math.Clamp(step, 1, 8));
    }

    [HttpGet("qualification")]
    public async Task<IActionResult> Qualification(CancellationToken cancellationToken)
    {
        var application = await GetCurrentApplicationAsync(cancellationToken);
        if (application is null) return RedirectToAction("Index", "Home");
        SetStep(1);
        return View(viewModelFactory.CreateQualification(application));
    }

    [HttpPost("qualification")]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> Qualification(QualificationViewModel model, long? expectedVersion, CancellationToken cancellationToken)
    {
        if (!ModelState.IsValid)
        {
            SetStep(1);
            return View(model);
        }

        var application = await GetCurrentApplicationAsync(cancellationToken);
        if (application is null) return RedirectToAction("Index", "Home");
        await applicationService.SaveQualificationAsync(application.Id, model.PropertyValue!.Value, model.Deposit!.Value, RequireVersion(expectedVersion), cancellationToken);
        SetStep(2);
        return RedirectToAction(nameof(Applicant));
    }

    [HttpGet("applicant")]
    public async Task<IActionResult> Applicant(CancellationToken cancellationToken)
    {
        var application = await GetCurrentApplicationAsync(cancellationToken);
        if (application is null) return RedirectToAction("Index", "Home");
        var prerequisiteRedirect = RedirectIfPrerequisitesMissing(application, 2);
        if (prerequisiteRedirect is not null) return prerequisiteRedirect;
        SetStep(2);
        return View(viewModelFactory.CreateApplicant(application));
    }

    [HttpPost("applicant")]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> Applicant(ApplicantViewModel model, long? expectedVersion, CancellationToken cancellationToken)
    {
        if (!ModelState.IsValid)
        {
            SetStep(2);
            return View(model);
        }

        var application = await GetCurrentApplicationAsync(cancellationToken);
        if (application is null) return RedirectToAction("Index", "Home");
        await applicationService.SaveApplicantAsync(application.Id, model.FirstName.Trim(), model.LastName.Trim(), model.Email.Trim(), model.PhoneNumber.Trim(), RequireVersion(expectedVersion), cancellationToken);
        SetStep(3);
        return RedirectToAction(nameof(Finances));
    }

    [HttpGet("finances")]
    public async Task<IActionResult> Finances(CancellationToken cancellationToken)
    {
        var application = await GetCurrentApplicationAsync(cancellationToken);
        if (application is null) return RedirectToAction("Index", "Home");
        var prerequisiteRedirect = RedirectIfPrerequisitesMissing(application, 3);
        if (prerequisiteRedirect is not null) return prerequisiteRedirect;
        SetStep(3);
        return View(new FinancesViewModel
        {
            AnnualIncome = application.AnnualIncome,
            MonthlyCommitments = application.MonthlyCommitments,
            EmploymentType = application.EmploymentType
        });
    }

    [HttpPost("finances")]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> Finances(FinancesViewModel model, long? expectedVersion, CancellationToken cancellationToken)
    {
        if (!ModelState.IsValid)
        {
            SetStep(3);
            return View(model);
        }

        var application = await GetCurrentApplicationAsync(cancellationToken);
        if (application is null) return RedirectToAction("Index", "Home");
        await applicationService.SaveFinancesAsync(application.Id, model.AnnualIncome!.Value, model.MonthlyCommitments!.Value, model.EmploymentType!.Value, RequireVersion(expectedVersion), cancellationToken);
        SetStep(4);
        return RedirectToAction(nameof(Connections));
    }

    [HttpGet("connections")]
    public async Task<IActionResult> Connections(CancellationToken cancellationToken)
    {
        var application = await GetCurrentApplicationAsync(cancellationToken);
        if (application is null) return RedirectToAction("Index", "Home");
        var prerequisiteRedirect = RedirectIfPrerequisitesMissing(application, 4);
        if (prerequisiteRedirect is not null) return prerequisiteRedirect;
        SetStep(4);
        return View(new ConnectionsViewModel
        {
            CreditCheckConsent = application.CreditCheckConsent
        });
    }

    [HttpPost("connections")]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> Connections(ConnectionsViewModel model, long? expectedVersion, CancellationToken cancellationToken)
    {
        var application = await GetCurrentApplicationAsync(cancellationToken);
        if (application is null) return RedirectToAction("Index", "Home");
        var prerequisiteRedirect = RedirectIfPrerequisitesMissing(application, 4);
        if (prerequisiteRedirect is not null) return prerequisiteRedirect;
        await applicationService.SaveConsentsAsync(application.Id, model.CreditCheckConsent, RequireVersion(expectedVersion), cancellationToken);
        SetStep(5);
        return RedirectToAction(nameof(DecisionInPrinciple));
    }

    [HttpGet("decision-in-principle")]
    public async Task<IActionResult> DecisionInPrinciple(CancellationToken cancellationToken)
    {
        var application = await GetCurrentApplicationAsync(cancellationToken);
        if (application is null) return RedirectToAction("Index", "Home");
        var prerequisiteRedirect = RedirectIfPrerequisitesMissing(application, 5);
        if (prerequisiteRedirect is not null) return prerequisiteRedirect;

        SetStep(5);
        return View(application);
    }

    [HttpPost("decision-in-principle/assess")]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> AssessDecisionInPrinciple(long? expectedVersion, CancellationToken cancellationToken)
    {
        var application = await GetCurrentApplicationAsync(cancellationToken);
        if (application is null) return Unauthorized();
        var prerequisiteRedirect = RedirectIfPrerequisitesMissing(application, 5);
        if (prerequisiteRedirect is not null) return BadRequest();

        var result = await applicationService.GenerateDecisionInPrincipleAsync(application.Id, RequireVersion(expectedVersion), cancellationToken);
        Response.Headers["X-Application-Version"] = result.Version.ToString(System.Globalization.CultureInfo.InvariantCulture);
        return PartialView("_DecisionInPrincipleResult", result);
    }

    [HttpPost("decision-in-principle")]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> ContinueFromDecisionInPrinciple(CancellationToken cancellationToken)
    {
        var application = await GetCurrentApplicationAsync(cancellationToken);
        if (application is null) return RedirectToAction("Index", "Home");
        if (application.DecisionInPrinciple is null)
        {
            return RedirectToAction(nameof(DecisionInPrinciple));
        }

        SetStep(6);
        return RedirectToAction(nameof(Products));
    }

    [HttpGet("products")]
    public async Task<IActionResult> Products(CancellationToken cancellationToken)
    {
        var application = await GetCurrentApplicationAsync(cancellationToken);
        if (application is null) return RedirectToAction("Index", "Home");
        var prerequisiteRedirect = RedirectIfPrerequisitesMissing(application, 6);
        if (prerequisiteRedirect is not null) return prerequisiteRedirect;
        SetStep(6);
        var products = await applicationService.GetEligibleProductsAsync(application.Id, cancellationToken);
        return View(new ProductsViewModel
        {
            SelectedProductId = application.SelectedProductId,
            LoanAmount = (application.PropertyValue ?? 0) - (application.Deposit ?? 0),
            DipOutcome = application.DecisionInPrinciple?.Outcome,
            Products = products
        });
    }

    [HttpPost("products")]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> Products(ProductsViewModel model, long? expectedVersion, CancellationToken cancellationToken)
    {
        var application = await GetCurrentApplicationAsync(cancellationToken);
        if (application is null) return RedirectToAction("Index", "Home");
        var prerequisiteRedirect = RedirectIfPrerequisitesMissing(application, 6);
        if (prerequisiteRedirect is not null) return prerequisiteRedirect;
        var eligibleProducts = await applicationService.GetEligibleProductsAsync(application.Id, cancellationToken);
        if (string.IsNullOrWhiteSpace(model.SelectedProductId) ||
            eligibleProducts.All(product => product.Id != model.SelectedProductId))
        {
            ModelState.AddModelError(nameof(model.SelectedProductId), "Choose an available mortgage product to continue.");
        }

        if (!ModelState.IsValid)
        {
            model.Products = eligibleProducts;
            model.LoanAmount = (application.PropertyValue ?? 0) - (application.Deposit ?? 0);
            model.DipOutcome = application.DecisionInPrinciple?.Outcome;
            SetStep(6);
            return View(model);
        }

        await applicationService.SelectProductAsync(application.Id, model.SelectedProductId!, RequireVersion(expectedVersion), cancellationToken);
        SetStep(7);
        return RedirectToAction(nameof(Review));
    }

    [HttpGet("documents")]
    public async Task<IActionResult> Documents(CancellationToken cancellationToken)
    {
        if (User.Identity?.IsAuthenticated != true)
            return RedirectToAction("Login", "Account", new { returnUrl = Url.Action(nameof(Documents)) });
        var application = await GetCurrentApplicationAsync(cancellationToken);
        if (application is null) return RedirectToAction("Index", "Home");
        if (application.Status == ApplicationStatus.InProgress) return RedirectToAction(nameof(Review));
        SetStep(8);
        return View(application);
    }

    [HttpPost("documents")]
    [ValidateAntiForgeryToken]
    [RequestSizeLimit(DocumentUploadLimits.MaximumFileBytes + 1024)]
    public async Task<IActionResult> Documents(IFormFile? document, long? expectedVersion, CancellationToken cancellationToken)
    {
        if (User.Identity?.IsAuthenticated != true) return Forbid();
        var application = await GetCurrentApplicationAsync(cancellationToken);
        if (application is null) return RedirectToAction("Index", "Home");
        if (application.Status == ApplicationStatus.InProgress) return RedirectToAction(nameof(Review));

        using var contentStream = document?.OpenReadStream();
        var validation = await documentUploadValidator.ValidateAsync(
            document?.FileName,
            document?.Length ?? 0,
            contentStream,
            application.Documents.Count,
            application.Documents.Sum(existing => existing.SizeInBytes),
            cancellationToken);
        if (!validation.IsValid)
        {
            ModelState.AddModelError(nameof(document), validation.ErrorMessage!);
        }
        else
        {
            await applicationService.AddDocumentAsync(application.Id, validation.SafeFileName!, validation.Contents!, RequireVersion(expectedVersion), cancellationToken);
            TempData["Notice"] = $"{validation.SafeFileName} was added to your application.";
            SetStep(8);
            return RedirectToAction(nameof(Documents));
        }

        SetStep(8);
        return View(application);
    }

    [HttpGet("documents/{documentId:guid}")]
    public async Task<IActionResult> DownloadDocument(Guid documentId, CancellationToken cancellationToken)
    {
        if (User.Identity?.IsAuthenticated != true) return Forbid();
        var application = await GetCurrentApplicationAsync(cancellationToken);
        if (application is null) return RedirectToAction("Index", "Home");
        var metadata = application.Documents.SingleOrDefault(document => document.Id == documentId);
        var contents = await applicationService.GetDocumentAsync(application.Id, documentId, cancellationToken);
        if (metadata is null || contents is null) return NotFound();
        var contentType = Path.GetExtension(metadata.FileName).ToLowerInvariant() switch
        {
            ".pdf" => "application/pdf",
            ".png" => "image/png",
            ".jpg" or ".jpeg" => "image/jpeg",
            _ => "application/octet-stream"
        };
        return File(contents, contentType, metadata.FileName);
    }

    [HttpGet("review")]
    public async Task<IActionResult> Review(CancellationToken cancellationToken)
    {
        var application = await GetCurrentApplicationAsync(cancellationToken);
        if (application is null) return RedirectToAction("Index", "Home");
        if (application.Status != ApplicationStatus.InProgress)
            return User.Identity?.IsAuthenticated == true
                ? RedirectToAction(nameof(Documents))
                : RedirectToAction("Login", "Account", new { returnUrl = Url.Action(nameof(Review)) });
        var prerequisiteRedirect = RedirectIfPrerequisitesMissing(application, 7);
        if (prerequisiteRedirect is not null) return prerequisiteRedirect;
        SetStep(7);
        if (User.Identity?.IsAuthenticated != true)
            return View("SignInToContinue");
        wizardSession.GetOrCreateSubmissionKey();
        return ReviewView(application);
    }

    [HttpPost("submit")]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> Submit(long? expectedVersion, CancellationToken cancellationToken)
    {
        if (User.Identity?.IsAuthenticated != true) return Forbid();
        if (CurrentApplicationId() is not Guid applicationId) return RedirectToAction("Index", "Home");
        var version = RequireVersion(expectedVersion);
        var submissionKey = wizardSession.GetOrCreateSubmissionKey();

        try
        {
            await applicationService.SubmitCustomerAsync(applicationId, version, submissionKey, cancellationToken);
        }
        catch (Exception exception) when (exception is InvalidOperationException or ArgumentException)
        {
            var application = await GetCurrentApplicationAsync(cancellationToken);
            if (application is null) return RedirectToAction("Index", "Home");
            ModelState.AddModelError(string.Empty, exception.Message);
            return ReviewView(application);
        }
        catch (Exception exception) when (exception is HttpRequestException ||
            exception is OperationCanceledException && !cancellationToken.IsCancellationRequested)
        {
            logger.LogWarning(exception, "Customer submission result is unknown; the same attempt can be retried.");
            return View("SubmissionPending", version);
        }

        wizardSession.CompleteSubmission(applicationId, submissionKey);
        return RedirectToAction(nameof(Submitted));
    }

    [HttpGet("submitted")]
    public async Task<IActionResult> Submitted(CancellationToken cancellationToken)
    {
        if (wizardSession.ReceiptApplicationId is not Guid id || wizardSession.ReceiptKey is not Guid key)
            return RedirectToAction("Index", "Home");
        var receipt = await applicationService.GetSubmissionReceiptAsync(id, key, cancellationToken);
        if (receipt is null)
        {
            wizardSession.ClearReceipt();
            return RedirectToAction("Index", "Home");
        }
        return View(receipt);
    }

    private IActionResult ReviewView(MortgageApplicationDto application)
    {
        var product = application.SelectedProduct;
        var loanAmount = (application.PropertyValue ?? 0) - (application.Deposit ?? 0);
        return View("Review", new ReviewViewModel
        {
            Application = application,
            Product = product,
            EstimatedMonthlyPayment = product is null ? null : MortgagePaymentCalculator.MonthlyPayment(loanAmount, product.InterestRate)
        });
    }

    private async Task<MortgageApplicationDto?> GetCurrentApplicationAsync(CancellationToken cancellationToken)
    {
        var id = CurrentApplicationId();
        if (id is null) return null;
        try
        {
            var application = await applicationService.GetAsync(id.Value, cancellationToken);
            ViewData["Version"] = HttpContext.Request.HasFormContentType
                ? (string?)HttpContext.Request.Form["expectedVersion"]
                : application.Version.ToString(System.Globalization.CultureInfo.InvariantCulture);
            return application;
        }
        catch (UnauthorizedAccessException) when (User.Identity?.IsAuthenticated == true)
        {
            return null;
        }
        catch (Exception exception) when (exception is KeyNotFoundException or UnauthorizedAccessException)
        {
            if (wizardSession.PendingSubmissionKey is Guid key &&
                await applicationService.GetSubmissionReceiptAsync(id.Value, key, cancellationToken) is not null)
            {
                wizardSession.CompleteSubmission(id.Value, key);
                TempData["SubmissionRecovered"] = true;
                return null;
            }
            wizardSession.Clear();
            return null;
        }
    }

    private Guid? CurrentApplicationId() => wizardSession.CurrentApplicationId;

    private static long RequireVersion(long? version) => version ?? throw new MortgageConcurrencyException();

    private void SetStep(int step) => wizardSession.SetStep(step);

    private IActionResult? RedirectIfPrerequisitesMissing(MortgageApplicationDto application, int requestedStep)
    {
        if (requestedStep > 1 && (application.PropertyValue is null || application.Deposit is null))
        {
            return RedirectToStep(1);
        }

        if (requestedStep > 2 &&
            (string.IsNullOrWhiteSpace(application.FirstName) ||
             string.IsNullOrWhiteSpace(application.LastName) ||
             string.IsNullOrWhiteSpace(application.Email) ||
             string.IsNullOrWhiteSpace(application.PhoneNumber)))
        {
            return RedirectToStep(2);
        }

        if (requestedStep > 3 && (application.AnnualIncome is null || application.EmploymentType is null))
        {
            return RedirectToStep(3);
        }

        if (requestedStep > 4 && !application.ConsentsRecorded)
        {
            return RedirectToStep(4);
        }

        if (requestedStep > 5 && application.DecisionInPrinciple is null)
        {
            return RedirectToStep(5);
        }

        if (requestedStep > 6 && application.SelectedProductId is null)
        {
            return RedirectToStep(6);
        }

        return null;
    }

    private IActionResult RedirectToStep(int step) => step switch
    {
        2 => RedirectToAction(nameof(Applicant)),
        3 => RedirectToAction(nameof(Finances)),
        4 => RedirectToAction(nameof(Connections)),
        5 => RedirectToAction(nameof(DecisionInPrinciple)),
        6 => RedirectToAction(nameof(Products)),
        7 => RedirectToAction(nameof(Review)),
        8 => RedirectToAction(nameof(Documents)),
        _ => RedirectToAction(nameof(Qualification))
    };

}
