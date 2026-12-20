using PD.Mortgages.Domain.Types;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.AspNetCore.Authentication.OpenIdConnect;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using PD.Mortgages.Abstractions.Services;
using PD.Mortgages.Customer.Web.Services;
using System.Security.Claims;

namespace PD.Mortgages.Customer.Web.Controllers;

[Route("account")]
[ResponseCache(Location = ResponseCacheLocation.None, NoStore = true)]
public sealed class AccountController(
    IConfiguration configuration,
    IWizardSession session,
    ICustomerAccountService accounts,
    ILogger<AccountController> logger) : Controller
{
    [HttpGet("login")]
    public IActionResult Login(string? returnUrl = null, Guid? linkToken = null)
    {
        if (!configuration.GetValue<bool>("CustomerIdentity:Enabled"))
            return StatusCode(503, "Customer sign-in is not configured. Contact the deployment administrator.");
        var destination = Url.IsLocalUrl(returnUrl) ? returnUrl! : Url.Action(nameof(Applications))!;
        var attach = Url.Action(nameof(Link), new
        {
            returnUrl = destination,
            linkToken = session.IsPendingAccountLink(linkToken) ? linkToken : null
        })!;
        if (User.Identity?.IsAuthenticated == true)
            return LocalRedirect(attach);
        return Challenge(new AuthenticationProperties { RedirectUri = attach }, OpenIdConnectDefaults.AuthenticationScheme);
    }

    [HttpPost("login-and-save")]
    [ValidateAntiForgeryToken]
    public IActionResult LoginAndSave(string? returnUrl = null) =>
        Login(returnUrl, session.BeginAccountLink());

    [Authorize]
    [HttpGet("link")]
    public IActionResult Link(string? returnUrl = null, Guid? linkToken = null)
    {
        ViewData["ReturnUrl"] = Url.IsLocalUrl(returnUrl) ? returnUrl : Url.Action(nameof(Applications));
        ViewData["Automatic"] = session.IsPendingAccountLink(linkToken);
        return session.CurrentApplicationId is null
            ? LocalRedirect((string)ViewData["ReturnUrl"]!)
            : View();
    }

    [Authorize]
    [HttpPost("link")]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> LinkDraft(string? returnUrl, CancellationToken cancellationToken)
    {
        var destination = Url.IsLocalUrl(returnUrl) ? returnUrl! : Url.Action(nameof(Applications))!;
        session.ClearPendingAccountLink();
        if (session.CurrentApplicationId is Guid id)
        {
            try
            {
                await accounts.TransferAsync(id, cancellationToken);
            }
            catch (Exception exception) when (exception is HttpRequestException or UnauthorizedAccessException or
                MortgageConcurrencyException or KeyNotFoundException ||
                exception is OperationCanceledException && !cancellationToken.IsCancellationRequested)
            {
                logger.LogWarning(exception, "Could not confirm the customer draft was saved to the account.");
                Response.StatusCode = exception switch
                {
                    UnauthorizedAccessException => StatusCodes.Status403Forbidden,
                    MortgageConcurrencyException => StatusCodes.Status409Conflict,
                    KeyNotFoundException => StatusCodes.Status404NotFound,
                    _ => StatusCodes.Status503ServiceUnavailable
                };
                ViewData["ReturnUrl"] = destination;
                ViewData["SaveFailed"] = true;
                ViewData["SaveError"] = exception is UnauthorizedAccessException
                    ? "This application may not be available to the account you signed in with. Contact support before continuing."
                    : exception is KeyNotFoundException
                        ? "We could not find this application. Contact support before continuing."
                        : "Please try saving again.";
                return View("Link");
            }

            var account = User.FindFirstValue("preferred_username") ?? User.FindFirstValue(ClaimTypes.Email);
            TempData["Notice"] = string.IsNullOrWhiteSpace(account)
                ? "Your application has been saved to your account. It has not been submitted."
                : $"Your application has been saved to {account}. It has not been submitted.";
        }
        return LocalRedirect(destination);
    }

    [Authorize]
    [HttpGet("applications")]
    public async Task<IActionResult> Applications(CancellationToken cancellationToken) =>
        View(await accounts.ListAsync(cancellationToken));

    [Authorize]
    [HttpPost("open/{id:guid}")]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> Open(Guid id, CancellationToken cancellationToken)
    {
        var applications = await accounts.ListAsync(cancellationToken);
        var application = applications.SingleOrDefault(item => item.Id == id);
        if (application is null) return NotFound();
        if (session.CurrentApplicationId is Guid current && current != id &&
            applications.All(item => item.Id != current))
            return Conflict("Link the current draft to your account before opening another application.");
        session.SetApplication(id, application.Status == PD.Mortgages.Domain.Types.Enums.ApplicationStatus.InProgress ? 1 : 8);
        return application.Status == PD.Mortgages.Domain.Types.Enums.ApplicationStatus.InProgress
            ? RedirectToAction("Resume", "Wizard")
            : RedirectToAction("Documents", "Wizard");
    }

    [Authorize]
    [HttpPost("start-another")]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> StartAnother(CancellationToken cancellationToken)
    {
        if (session.CurrentApplicationId is Guid current &&
            (await accounts.ListAsync(cancellationToken)).All(application => application.Id != current))
            return Conflict("Link the current draft to your account before starting another application.");
        session.Clear();
        return RedirectToAction("Index", "Home");
    }

    [Authorize]
    [HttpPost("logout")]
    [ValidateAntiForgeryToken]
    public IActionResult Logout(bool confirmDraftLoss = false)
    {
        if (session.CurrentApplicationId is not null && !confirmDraftLoss)
            return View("ConfirmLogout");
        session.Clear();
        return SignOut(new AuthenticationProperties { RedirectUri = Url.Action("Index", "Home") },
            CookieAuthenticationDefaults.AuthenticationScheme, OpenIdConnectDefaults.AuthenticationScheme);
    }
}
