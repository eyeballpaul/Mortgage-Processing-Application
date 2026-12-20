using System.Net;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Http.Resilience;
using Polly.CircuitBreaker;
using Polly.Timeout;

namespace PD.Mortgages.Client;

/// <summary>
/// Standard resilience for the web apps' calls to the Mortgage API: one request budget per client with a shorter
/// per-attempt timeout, retries for safe methods only, and the default circuit breaker sized to the budget.
/// Pipeline failures surface as <see cref="HttpRequestException"/> with a 503 status so existing
/// "temporarily unavailable" handling applies. Default request loggers are removed; the API logs each request.
/// </summary>
public static class MortgageApiResilience
{
    public static IHttpClientBuilder AddMortgageApiResilience(this IHttpClientBuilder builder, TimeSpan requestBudget)
    {
        var attemptTimeout = requestBudget * 0.8;
        builder.RemoveAllLoggers();
        builder.AddHttpMessageHandler(() => new PipelineFailureTranslationHandler());
        builder.AddStandardResilienceHandler(options =>
        {
            options.TotalRequestTimeout.Timeout = requestBudget;
            options.AttemptTimeout.Timeout = attemptTimeout;
            options.CircuitBreaker.SamplingDuration = attemptTimeout * 2;
            options.Retry.DisableForUnsafeHttpMethods();
        });
        return builder;
    }

    internal sealed class PipelineFailureTranslationHandler : DelegatingHandler
    {
        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            try
            {
                return await base.SendAsync(request, cancellationToken);
            }
            catch (BrokenCircuitException exception)
            {
                throw new HttpRequestException("The Mortgage API is temporarily unavailable.", exception, HttpStatusCode.ServiceUnavailable);
            }
            catch (TimeoutRejectedException exception)
            {
                throw new HttpRequestException("The Mortgage API did not respond in time.", exception, HttpStatusCode.ServiceUnavailable);
            }
        }
    }
}
