using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using PD.Mortgages.Staff.Web.Security;

namespace PD.Mortgages.Staff.Web.Controllers;

[Authorize(Policy = StaffAuthorization.AdminPolicy)]
[Route("admin")]
[ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
public sealed class AdminController(CustomerHealthCheck customerHealthCheck) : Controller
{
    [HttpGet("")]
    public IActionResult Index() => View();

    [HttpPost("customer-health")]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> CustomerHealth(CancellationToken cancellationToken)
    {
        ViewData["CustomerHealthResult"] = await customerHealthCheck.RunAsync(cancellationToken);
        return View("Index");
    }
}
