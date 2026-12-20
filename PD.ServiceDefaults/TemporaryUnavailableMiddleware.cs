using System.Data.Common;

namespace PD.ServiceDefaults;

public sealed class TemporaryUnavailableMiddleware(RequestDelegate next, ILogger<TemporaryUnavailableMiddleware> logger)
{
    public async Task InvokeAsync(HttpContext context)
    {
        try
        {
            await next(context);
        }
        catch (Exception exception) when (!context.RequestAborted.IsCancellationRequested &&
                                          IsUnavailable(exception) &&
                                          !context.Response.HasStarted)
        {
            logger.LogError(exception, "A required service is temporarily unavailable.");
            context.Response.Clear();
            context.Response.StatusCode = StatusCodes.Status503ServiceUnavailable;
            context.Response.ContentType = "text/html; charset=utf-8";
            await context.Response.WriteAsync(
                "<!doctype html><html lang=\"en\"><head><title>Temporarily unavailable</title></head>" +
                "<body><main><h1>Service temporarily unavailable</h1>" +
                "<p>We cannot access the service right now. Please wait a moment and try again.</p>" +
                "<p>If you were submitting an application, check its status before trying again.</p></main></body></html>",
                context.RequestAborted);
        }
    }

    private static bool IsUnavailable(Exception exception)
    {
        for (var current = exception; current is not null; current = current.InnerException)
        {
            if (current is DbException or HttpRequestException or IOException or OperationCanceledException)
                return true;
        }
        return false;
    }
}
