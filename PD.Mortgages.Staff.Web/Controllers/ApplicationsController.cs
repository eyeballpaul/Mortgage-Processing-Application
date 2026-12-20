using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.ModelBinding;
using PD.Mortgages.Abstractions.Models;
using PD.Mortgages.Abstractions.Services;
using PD.Mortgages.Domain.Types.Enums;
using PD.Mortgages.Domain.Types;
using PD.Mortgages.Staff.Web.Models;

namespace PD.Mortgages.Staff.Web.Controllers;

[Route("")]
[StaffConcurrencyFilter]
public sealed class ApplicationsController(IMortgageApplicationService applicationService) : Controller
{
    [HttpGet]
    public async Task<IActionResult> Index(string? search, ApplicationStatus? status, int page = 1, CancellationToken cancellationToken = default)
    {
        const int pageSize = 25;
        var results = await applicationService.SearchForStaffAsync(search, status, page, pageSize, cancellationToken);
        var model = new StaffDashboardViewModel
        {
            Search = search,
            Status = status,
            Applications = results.Applications,
            TotalCount = results.TotalCount,
            Page = results.Page,
            PageSize = results.PageSize,
            TotalPages = results.TotalPages
        };
        return View(model);
    }

    [HttpGet("applications/{id:guid}")]
    public async Task<IActionResult> Edit(Guid id, CancellationToken cancellationToken)
    {
        try
        {
            var application = await applicationService.GetForStaffAsync(id, cancellationToken);
            if (application.Status == ApplicationStatus.InProgress)
            {
                return RedirectToAction("Step", "ApplicationWizard", new { id, step = 1 });
            }

            var model = FromApplication(application);
            return View(model);
        }
        catch (KeyNotFoundException)
        {
            return NotFound();
        }
    }

    [HttpGet("applications/audit")]
    public IActionResult FindAudit(string? id)
    {
        if (!ApplicationReference.TryParse(id, out var applicationId) || applicationId == Guid.Empty)
            return BadRequest("Enter a valid application reference or full application ID.");
        return RedirectToAction(nameof(AuditTrail), new { id = applicationId });
    }

    [HttpGet("applications/{id:guid}/audit")]
    public async Task<IActionResult> AuditTrail(Guid id, int page = 1, CancellationToken cancellationToken = default)
    {
        const int pageSize = 25;
        try
        {
            var audit = await applicationService.GetAuditTrailForStaffAsync(id, page, pageSize, cancellationToken);
            ApplicationStatus? status;
            try
            {
                status = (await applicationService.GetForStaffAsync(id, cancellationToken)).Status;
            }
            catch (KeyNotFoundException)
            {
                status = null;
            }
            return View(new StaffAuditTrailViewModel
            {
                ApplicationId = id,
                Status = status,
                Events = audit.Events,
                TotalCount = audit.TotalCount,
                Page = audit.Page,
                PageSize = audit.PageSize,
                TotalPages = audit.TotalPages
            });
        }
        catch (KeyNotFoundException)
        {
            return NotFound();
        }
    }

    [HttpGet("applications/{id:guid}/documents/{documentId:guid}")]
    public async Task<IActionResult> DownloadDocument(Guid id, Guid documentId, CancellationToken cancellationToken)
    {
        try
        {
            var application = await applicationService.GetForStaffAsync(id, cancellationToken);
            var document = application.Documents.SingleOrDefault(item => item.Id == documentId);
            if (document is null)
            {
                return NotFound();
            }

            var contents = await applicationService.GetDocumentAsync(id, documentId, cancellationToken);
            return contents is null
                ? NotFound()
                : File(contents, "application/octet-stream", document.FileName);
        }
        catch (KeyNotFoundException)
        {
            return NotFound();
        }
    }

    [HttpGet("applications/{id:guid}/document-review")]
    public async Task<IActionResult> DocumentReview(Guid id,
        [FromServices] IMortgageDocumentReviewService reviewService, CancellationToken cancellationToken)
    {
        try
        {
            var application = await applicationService.GetForStaffAsync(id, cancellationToken);
            var reviews = await reviewService.GetReviewsAsync(id, cancellationToken);
            return View(new DocumentReviewsViewModel(application, reviews));
        }
        catch (KeyNotFoundException)
        {
            return NotFound();
        }
    }

    [HttpPost("applications/{id:guid}/document-review/{documentId:guid}")]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> SaveDocumentReview(Guid id, Guid documentId, [BindRequired] MortgageDocumentType type,
        string? value1, string? value2, [BindRequired] long expectedVersion,
        [FromServices] IMortgageDocumentReviewService reviewService, CancellationToken cancellationToken)
    {
        if (!ModelState.IsValid || expectedVersion < 0 || !Enum.IsDefined(type))
            return BadRequest("A valid document type and application version are required.");
        var keys = type switch
        {
            MortgageDocumentType.ProofOfIncome => ("GrossPay", "PayPeriod"),
            MortgageDocumentType.ProofOfAddress => ("Address", "DocumentDate"),
            MortgageDocumentType.ProofOfIdentity => ("DocumentKind", "ExpiryDate"),
            MortgageDocumentType.Unclassified => ("", ""),
            _ => throw new ArgumentOutOfRangeException(nameof(type))
        };
        var values = new Dictionary<string, string>();
        if (!string.IsNullOrWhiteSpace(value1) && keys.Item1.Length > 0) values[keys.Item1] = value1.Trim();
        if (!string.IsNullOrWhiteSpace(value2) && keys.Item2.Length > 0) values[keys.Item2] = value2.Trim();
        await reviewService.SetReviewAsync(id, documentId, type, values, expectedVersion, cancellationToken);
        TempData["Notice"] = "Document review saved; verify it after checking the document.";
        return RedirectToAction(nameof(DocumentReview), new { id });
    }

    [HttpPost("applications/{id:guid}/document-review/{documentId:guid}/verification")]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> VerifyDocument(Guid id, Guid documentId, [BindRequired] bool verified, [BindRequired] long expectedVersion,
        [FromServices] IMortgageDocumentReviewService reviewService, CancellationToken cancellationToken)
    {
        if (!ModelState.IsValid || expectedVersion < 0)
            return BadRequest("A verification choice and application version are required.");
        await reviewService.SetVerificationAsync(id, documentId, verified, expectedVersion, cancellationToken);
        TempData["Notice"] = verified ? "Document marked as verified." : "Document verification removed.";
        return RedirectToAction(nameof(DocumentReview), new { id });
    }

    [HttpPost("applications/{id:guid}/document-review/{documentId:guid}/analysis")]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> AnalyzeDocument(Guid id, Guid documentId, [BindRequired] long expectedVersion,
        [FromServices] IMortgageDocumentAnalysisService analysis, CancellationToken cancellationToken)
    {
        if (!ModelState.IsValid || expectedVersion < 0)
            return BadRequest("A valid application version is required.");
        try
        {
            await analysis.AnalyzeAsync(id, documentId, expectedVersion, cancellationToken);
            TempData["AnalysisNotice"] = "Analysis complete. Check the type and values before verification.";
        }
        catch (ArgumentException exception)
        {
            TempData["AnalysisError"] = $"Analysis could not be completed: {exception.Message}";
        }
        catch (HttpRequestException)
        {
            TempData["AnalysisError"] = "Analysis is unavailable or its outcome is uncertain. Check the service before trying again.";
        }
        TempData["AnalysisDocumentId"] = documentId.ToString();
        return RedirectToAction(nameof(DocumentReview), null, new { id }, $"document-{documentId}");
    }

    [HttpPost("applications/{id:guid}/document-review/upload")]
    [ValidateAntiForgeryToken]
    [RequestSizeLimit(DocumentUploadLimits.MaximumFileBytes + 1024)]
    public async Task<IActionResult> UploadStaffDocument(Guid id, IFormFile? document, [BindRequired] long expectedVersion,
        [FromServices] IDocumentUploadValidator validator, CancellationToken cancellationToken)
    {
        if (!ModelState.IsValid || expectedVersion < 0)
            return BadRequest("A valid application version is required.");
        var application = await applicationService.GetForStaffAsync(id, cancellationToken);
        using var contents = document?.OpenReadStream();
        var validation = await validator.ValidateAsync(document?.FileName, document?.Length ?? 0, contents,
            application.Documents.Count, application.Documents.Sum(item => item.SizeInBytes), cancellationToken);
        if (!validation.IsValid)
        {
            TempData["UploadError"] = validation.ErrorMessage;
            return RedirectToAction(nameof(DocumentReview), new { id });
        }
        await applicationService.AddDocumentAsync(id, validation.SafeFileName!, validation.Contents!, expectedVersion, cancellationToken);
        TempData["Notice"] = "Document uploaded.";
        return RedirectToAction(nameof(DocumentReview), new { id });
    }

    private static StaffApplicationViewModel FromApplication(MortgageApplicationDto application) => new()
    {
        Id = application.Id,
        Status = application.Status,
        CreatedByEmployeeId = application.CreatedByEmployeeId,
        CreatedByEmployeeName = application.CreatedByEmployeeName,
        CreatedAtUtc = application.CreatedAtUtc,
        FirstName = application.FirstName ?? string.Empty,
        LastName = application.LastName ?? string.Empty,
        Email = application.Email ?? string.Empty,
        PhoneNumber = application.PhoneNumber ?? string.Empty,
        PropertyValue = application.PropertyValue,
        Deposit = application.Deposit,
        AnnualIncome = application.AnnualIncome,
        MonthlyCommitments = application.MonthlyCommitments,
        EmploymentType = application.EmploymentType,
        CreditCheckConsent = application.CreditCheckConsent,
        SelectedProductId = application.SelectedProductId,
        SelectedProduct = application.SelectedProduct,
        DecisionInPrinciple = application.DecisionInPrinciple,
        Documents = application.Documents,
        FinancialCorrectionReviewRequired = application.FinancialCorrectionReviewRequired,
        FinancialCorrectionFollowUpRequired = application.FinancialCorrectionFollowUpRequired
    };
}
