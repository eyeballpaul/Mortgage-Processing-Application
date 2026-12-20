using System.Collections.Concurrent;
using System.Diagnostics;
using System.Diagnostics.Metrics;

namespace PD.ServiceDefaults;

public sealed class RequestTelemetryMiddleware(RequestDelegate next, IHostEnvironment environment, ILogger<RequestTelemetryMiddleware> logger)
{
    private static readonly ConcurrentDictionary<string, Counter<long>> Counters = new(StringComparer.Ordinal);

    // Meter and counter names are keyed by the host application, not this shared assembly,
    // so each app keeps the metric name it emitted before the middleware was shared.
    private readonly Counter<long> _requestCounter = Counters.GetOrAdd(environment.ApplicationName, serviceName =>
        new Meter(serviceName).CreateCounter<long>(serviceName switch
        {
            "PD.Mortgages.Customer.Web" or "PD.Mortgages.Customer.Web" => "mortgage_web_requests_total",
            "PD.Products.Api" => "product_api_requests_total",
            "PD.Mortgages.Api" => "mortgage_api_requests_total",
            "PD.Eligibility.Api" => "eligibility_api_requests_total",
            _ => "staff_web_requests_total"
        }));

    public async Task InvokeAsync(HttpContext context)
    {
        var activity = Activity.Current;
        var suppliedId = context.Request.Headers["X-Correlation-ID"].FirstOrDefault();
        var correlationId = suppliedId is { Length: > 0 and <= 64 } && suppliedId.All(char.IsLetterOrDigit)
            ? suppliedId
            : activity?.TraceId.ToString() ?? Guid.NewGuid().ToString("N");
        context.Response.Headers["X-Correlation-ID"] = correlationId;

        var started = Stopwatch.GetTimestamp();
        var failed = false;
        try
        {
            await next(context);
        }
        catch
        {
            failed = true;
            throw;
        }
        finally
        {
            if (!context.Request.Path.StartsWithSegments("/health"))
            {
                var route = context.GetEndpoint()?.DisplayName ?? "unmatched";
                _requestCounter.Add(1, new KeyValuePair<string, object?>("route", route));
                logger.LogInformation(
                    "HTTP {Method} {Route} returned {StatusCode} in {ElapsedMs} ms; TraceId {TraceId}, SpanId {SpanId}, CorrelationId {CorrelationId}",
                    context.Request.Method,
                    route,
                    failed ? 500 : context.Response.StatusCode,
                    Stopwatch.GetElapsedTime(started).TotalMilliseconds,
                    activity?.TraceId.ToString(),
                    activity?.SpanId.ToString(),
                    correlationId);
            }
        }
    }
}
