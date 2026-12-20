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
[Route("api/v1/mortgages/staff/{applicationId:guid}/document-reviews")]
[Authorize(Policy = "MortgageStaff")]
public sealed class DocumentReviewsController(IMortgageDocumentReviewService reviews) : ControllerBase
{
    [HttpGet]
    public async Task<ActionResult<DocumentReviewsResponse>> Get(Guid applicationId, CancellationToken cancellationToken) =>
        Ok(MortgageContractMapper.ToContract(await reviews.GetReviewsAsync(applicationId, cancellationToken)));

    [HttpPut("{documentId:guid}")]
    public async Task<IActionResult> Update(Guid applicationId, Guid documentId, UpdateDocumentReviewRequest request,
        [FromHeader(Name = "X-Expected-Version"), Required, Range(0, long.MaxValue)] long? expectedVersion,
        CancellationToken cancellationToken)
    {
        await reviews.SetReviewAsync(applicationId, documentId, MortgageContractMapper.ToApplication(request.Type),
            request.Values, expectedVersion!.Value, cancellationToken);
        return NoContent();
    }

    [HttpPut("{documentId:guid}/verification")]
    public async Task<IActionResult> SetVerification(Guid applicationId, Guid documentId, UpdateDocumentVerificationRequest request,
        [FromHeader(Name = "X-Expected-Version"), Required, Range(0, long.MaxValue)] long? expectedVersion,
        CancellationToken cancellationToken)
    {
        await reviews.SetVerificationAsync(applicationId, documentId, request.Verified, expectedVersion!.Value, cancellationToken);
        return NoContent();
    }

    [HttpPost("{documentId:guid}/analysis")]
    public async Task<IActionResult> Analyze(Guid applicationId, Guid documentId,
        [FromHeader(Name = "X-Expected-Version"), Required, Range(0, long.MaxValue)] long? expectedVersion,
        [FromServices] IMortgageDocumentAnalysisService analysis, CancellationToken cancellationToken)
    {
        await analysis.AnalyzeAsync(applicationId, documentId, expectedVersion!.Value, cancellationToken);
        return NoContent();
    }
}
