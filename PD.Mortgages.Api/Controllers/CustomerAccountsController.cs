using PD.Mortgages.Transport;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using PD.Mortgages.Abstractions.Models;
using PD.Mortgages.Abstractions.Services;
using PD.Mortgages.Application.Services;
using PD.Mortgages.Contracts;

namespace PD.Mortgages.Api.Controllers;

[ApiController]
[Route("api/v1/mortgages/customer")]
[Authorize(Policy = "MortgageCaller")]
public sealed class CustomerAccountsController(ICustomerAccountService accounts) : ControllerBase
{
    [HttpGet("applications")]
    public async Task<ActionResult<IReadOnlyList<ApplicationResponse>>> List(CancellationToken cancellationToken) =>
        Ok((await accounts.ListAsync(cancellationToken)).Select(MortgageContractMapper.ToContract).ToList());

    [HttpPost("applications/{id:guid}/transfer")]
    public async Task<IActionResult> Transfer(Guid id, CancellationToken cancellationToken)
    {
        await accounts.TransferAsync(id, cancellationToken);
        return NoContent();
    }
}
