using PD.Mortgages.Domain.Types;
using Microsoft.AspNetCore.Diagnostics;
using Microsoft.AspNetCore.Mvc;
using PD.Mortgages.Contracts;
using PD.Mortgages.Abstractions.Services;
using PD.Mortgages.Application.Services;
using System.Data.Common;

namespace PD.Mortgages.Api.Middleware;

public sealed class MortgageApiExceptionHandler(ILogger<MortgageApiExceptionHandler> logger) : IExceptionHandler
{
    public async ValueTask<bool> TryHandleAsync(HttpContext context, Exception exception, CancellationToken cancellationToken)
    {
        var status = IsDatabaseFailure(exception) ? StatusCodes.Status503ServiceUnavailable : exception switch
        {
            KeyNotFoundException => StatusCodes.Status404NotFound,
            UnauthorizedAccessException => StatusCodes.Status403Forbidden,
            ArgumentException => StatusCodes.Status400BadRequest,
            EligibilityUnavailableException => StatusCodes.Status503ServiceUnavailable,
            DocumentAnalysisUnavailableException => StatusCodes.Status503ServiceUnavailable,
            MortgageConcurrencyException => StatusCodes.Status409Conflict,
            InvalidOperationException => StatusCodes.Status409Conflict,
            _ => StatusCodes.Status500InternalServerError
        };
        logger.LogError(exception, "Mortgage API request failed with status {Status}", status);
        context.Response.StatusCode = status;
        context.Response.ContentType = "application/problem+json";
        
        var problemDetails = new ProblemDetails
        {
            Status = status,
            Type = exception switch
            {
                UnauthorizedAccessException => MortgageApiProblems.ApplicationUnavailable,
                KeyNotFoundException => MortgageApiProblems.ApplicationNotFound,
                MortgageConcurrencyException => MortgageApiProblems.ConcurrencyConflict,
                _ => null
            },
            Title = status == StatusCodes.Status500InternalServerError ? "Internal server error" : "Mortgage operation failed",
            Detail = status == StatusCodes.Status503ServiceUnavailable
                ? "The service is temporarily unavailable. Please try again."
                : status == StatusCodes.Status500InternalServerError ? "The operation could not be completed." : exception.Message
        };
        
        await context.Response.WriteAsJsonAsync(problemDetails, options: null, cancellationToken: cancellationToken);
        
        return true;
    }

    private static bool IsDatabaseFailure(Exception exception)
    {
        for (var current = exception; current is not null; current = current.InnerException)
        {
            if (current is DbException)
                return true;
        }
        return false;
    }
}
