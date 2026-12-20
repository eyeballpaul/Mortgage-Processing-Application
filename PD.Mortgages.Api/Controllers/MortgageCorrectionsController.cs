using PD.Mortgages.Transport;
using System.ComponentModel.DataAnnotations;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using PD.Mortgages.Abstractions.Models;
using PD.Mortgages.Abstractions.Services;
using PD.Mortgages.Application.Services;
using PD.Mortgages.Contracts;

namespace PD.Mortgages.Api.Controllers;

[ApiController]
[Route("api/v1/mortgages/staff/{id:guid}/corrections")]
[Authorize(Policy = "MortgageCaller")]
[Authorize(Policy = "MortgageStaff")]
public sealed class MortgageCorrectionsController(IMortgageCorrectionService corrections) : ControllerBase
{
    [HttpGet]
    public async Task<ActionResult<ApplicationCorrectionHistoryResponse>> Get(Guid id, CancellationToken cancellationToken) =>
        Ok(MortgageContractMapper.ToContract(await corrections.GetCorrectionsAsync(id, cancellationToken)));

    [HttpPost]
    public async Task<IActionResult> Correct(Guid id, CorrectApplicationRequest request,
        [FromHeader(Name = "X-Expected-Version"), Required, Range(0, long.MaxValue)] long? expectedVersion,
        CancellationToken cancellationToken)
    {
        await corrections.CorrectAsync(id, MortgageContractMapper.ToApplication(request.Values), request.Reason,
            expectedVersion!.Value, cancellationToken);
        return NoContent();
    }

    [HttpPost("reassess")]
    public async Task<IActionResult> Reassess(Guid id,
        [FromHeader(Name = "X-Expected-Version"), Required, Range(0, long.MaxValue)] long? expectedVersion,
        CancellationToken cancellationToken)
    {
        await corrections.ReassessAsync(id, expectedVersion!.Value, cancellationToken);
        return NoContent();
    }

    [HttpPost("confirm-review")]
    public async Task<IActionResult> ConfirmReview(Guid id,
        [FromHeader(Name = "X-Expected-Version"), Required, Range(0, long.MaxValue)] long? expectedVersion,
        CancellationToken cancellationToken)
    {
        await corrections.ConfirmReviewAsync(id, expectedVersion!.Value, cancellationToken);
        return NoContent();
    }
}
