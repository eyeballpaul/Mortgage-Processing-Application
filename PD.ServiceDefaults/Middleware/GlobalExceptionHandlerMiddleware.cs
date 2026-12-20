using System.Data.Common;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Logging;
using Serilog;

namespace PD.ServiceDefaults.Middleware;

public class GlobalExceptionHandlerMiddleware(RequestDelegate next, Microsoft.Extensions.Logging.ILogger<GlobalExceptionHandlerMiddleware> logger)
{
    public async Task InvokeAsync(HttpContext context)
    {
        try
        {
            await next(context);
        }
        catch (Exception exception)
        {
            var correlationId = context.Items["CorrelationId"]?.ToString() ?? Guid.NewGuid().ToString("N");
            await HandleExceptionAsync(context, exception, correlationId, logger);
        }
    }

    private static bool IsKnownApiException(string? typeName)
    {
        // Mortgage API has specific exception handling via MortgageApiExceptionHandler
        return typeName switch
        {
            "PD.Mortgages.Application.Services.MortgageConcurrencyException" => true,
            "PD.Mortgages.Application.Services.EligibilityUnavailableException" => true,
            _ => false
        };
    }

    private static Task HandleExceptionAsync(HttpContext context, Exception exception, string correlationId, Microsoft.Extensions.Logging.ILogger logger)
    {
        var (statusCode, errorType, title) = MapExceptionToResponse(exception);

        logger.LogError(exception, 
            "Unhandled exception - Method: {Method}, Path: {Path}, CorrelationId: {CorrelationId}, StatusCode: {StatusCode}",
            context.Request.Method,
            context.Request.Path,
            correlationId,
            statusCode);

        // Only set response if headers haven't been sent yet
        if (!context.Response.HasStarted)
        {
            context.Response.StatusCode = statusCode;
            context.Response.ContentType = "application/problem+json; charset=utf-8";

            var problemDetails = new ProblemDetails
            {
                Type = errorType,
                Title = title,
                Status = statusCode,
                Detail = GetDetailMessage(exception, context.RequestServices.GetRequiredService<IWebHostEnvironment>().IsProduction()),
                Instance = $"{context.Request.Method} {context.Request.Path}",
                Extensions = new Dictionary<string, object?>
                {
                    { "traceId", correlationId }
                }
            };

            var json = System.Text.Json.JsonSerializer.Serialize(problemDetails);
            return context.Response.WriteAsync(json);
        }

        return Task.CompletedTask;
    }

    private static (int statusCode, string? errorType, string title) MapExceptionToResponse(Exception exception)
    {
        var exceptionTypeName = exception.GetType().FullName;
        
        return exception switch
        {
            KeyNotFoundException => (StatusCodes.Status404NotFound, "https://api.example.com/errors/not-found", "Resource Not Found"),
            UnauthorizedAccessException => (StatusCodes.Status403Forbidden, "urn:pd-mortgages:application-unavailable", "Access Forbidden"),
            ArgumentException => (StatusCodes.Status400BadRequest, "https://api.example.com/errors/validation", "Invalid Request"),
            InvalidOperationException => (StatusCodes.Status400BadRequest, "https://api.example.com/errors/operation", "Operation Failed"),
            _ when exceptionTypeName == "PD.Mortgages.Application.Services.EligibilityUnavailableException" => 
                (StatusCodes.Status503ServiceUnavailable, "https://api.example.com/errors/service-unavailable", "Service Temporarily Unavailable"),
            _ when exceptionTypeName == "PD.Mortgages.Application.Services.MortgageConcurrencyException" => 
                (StatusCodes.Status409Conflict, "urn:pd-mortgages:concurrency-conflict", "Conflict"),
            _ when IsDatabaseFailure(exception) => (StatusCodes.Status503ServiceUnavailable, "https://api.example.com/errors/service-unavailable", "Service Temporarily Unavailable"),
            _ => (StatusCodes.Status500InternalServerError, "https://api.example.com/errors/internal", "Internal Server Error")
        };
    }

    private static string GetDetailMessage(Exception exception, bool isProduction)
    {
        var exceptionTypeName = exception.GetType().FullName;
        
        if (isProduction)
        {
            return exception switch
            {
                KeyNotFoundException => "The requested resource could not be found.",
                UnauthorizedAccessException => "You do not have permission to access this resource.",
                InvalidOperationException or ArgumentException => exception.Message,
                _ when exceptionTypeName == "PD.Mortgages.Application.Services.EligibilityUnavailableException" => 
                    "The service is temporarily unavailable. Please try again later.",
                _ when exceptionTypeName == "PD.Mortgages.Application.Services.MortgageConcurrencyException" => 
                    exception.Message,
                _ when IsDatabaseFailure(exception) => "The service is temporarily unavailable. Please try again later.",
                _ => "An unexpected error occurred. Please try again later."
            };
        }

        return exception.Message;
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

public static class GlobalExceptionHandlerMiddlewareExtensions
{
    public static IApplicationBuilder UseGlobalExceptionHandler(this IApplicationBuilder app)
    {
        return app.UseMiddleware<GlobalExceptionHandlerMiddleware>();
    }
}
