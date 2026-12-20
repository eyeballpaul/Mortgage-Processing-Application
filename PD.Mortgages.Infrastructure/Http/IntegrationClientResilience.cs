using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Http.Resilience;
using Polly;

namespace PD.Mortgages.Infrastructure.Http;

/// <summary>
/// Standard resilience pipelines for the Mortgage API's calls to the Products and Eligibility services.
/// Both share one request budget covering every attempt and a circuit breaker that counts service
/// timeouts and transient failures but not cancellation by the caller. The per-attempt timeout is
/// shorter than the budget so that a slow service is recorded by the breaker rather than only by the
/// outer budget. The default HttpClient request loggers are removed because they log full URLs, which
/// for Products include the customer's property value and deposit.
/// </summary>
public static class IntegrationClientResilience
{
    public static readonly TimeSpan DefaultRequestBudget = TimeSpan.FromSeconds(10);
    public static readonly TimeSpan DefaultAttemptTimeout = TimeSpan.FromSeconds(8);
    public static readonly TimeSpan CircuitBreakDuration = TimeSpan.FromSeconds(30);

    /// <summary>Products reads are idempotent, so transient failures are retried twice within the budget.</summary>
    public static IHttpClientBuilder AddProductServiceResilience(
        this IHttpClientBuilder builder, TimeSpan? requestBudget = null, TimeSpan? attemptTimeout = null)
    {
        builder.RemoveAllLoggers();
        builder.AddStandardResilienceHandler(options =>
        {
            Configure(options, requestBudget ?? DefaultRequestBudget, attemptTimeout ?? DefaultAttemptTimeout);
            options.Retry.MaxRetryAttempts = 2;
            options.Retry.Delay = TimeSpan.FromMilliseconds(100);
            options.Retry.BackoffType = DelayBackoffType.Exponential;
            options.Retry.UseJitter = true;
        });
        return builder.AddHttpMessageHandler<ResponseBufferingHandler>();
    }

    /// <summary>Eligibility assessments are POSTs and are never retried automatically.</summary>
    public static IHttpClientBuilder AddEligibilityServiceResilience(
        this IHttpClientBuilder builder, TimeSpan? requestBudget = null, TimeSpan? attemptTimeout = null)
    {
        builder.RemoveAllLoggers();
        builder.AddStandardResilienceHandler(options =>
        {
            Configure(options, requestBudget ?? DefaultRequestBudget, attemptTimeout ?? DefaultAttemptTimeout);
            options.Retry.DisableForUnsafeHttpMethods();
        });
        return builder.AddHttpMessageHandler<ResponseBufferingHandler>();
    }

    private static void Configure(HttpStandardResilienceOptions options, TimeSpan requestBudget, TimeSpan attemptTimeout)
    {
        if (attemptTimeout >= requestBudget)
            throw new ArgumentOutOfRangeException(nameof(attemptTimeout), "The attempt timeout must be shorter than the request budget.");
        options.TotalRequestTimeout.Timeout = requestBudget;
        options.AttemptTimeout.Timeout = attemptTimeout;
        // Open for 30 seconds once at least half of three or more sampled calls in the sampling window failed.
        options.CircuitBreaker.MinimumThroughput = 3;
        options.CircuitBreaker.FailureRatio = 0.5;
        options.CircuitBreaker.SamplingDuration = Max(TimeSpan.FromSeconds(30), attemptTimeout * 2);
        options.CircuitBreaker.BreakDuration = CircuitBreakDuration;
    }

    private static TimeSpan Max(TimeSpan left, TimeSpan right) => left >= right ? left : right;
}
