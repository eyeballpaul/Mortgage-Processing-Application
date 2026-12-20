using System.Net;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;
using PD.Mortgages.Infrastructure.Http;
using PD.Mortgages.Infrastructure.Products;
using Polly.CircuitBreaker;
using Polly.Timeout;

namespace PD.Mortgages.Tests;

public sealed class ProductResilienceTests
{
    [Fact]
    public async Task ProductReadsUseLocalFallbackWhenServiceIsUnavailable()
    {
        var transport = new StubHandler((_, _) => throw new HttpRequestException("service unavailable"));
        await using var services = BuildServices(transport);
        var client = new ProductCatalogClient(CreateClient(services), new LocalProductCatalogFallback());

        var products = await client.GetProductsAsync(TestContext.Current.CancellationToken);

        Assert.Equal(4, products.Count);
    }

    [Fact]
    public async Task TransientResponsesAreRetriedTwiceThenTheCircuitOpens()
    {
        var transport = new StubHandler((_, _) => Task.FromResult(new HttpResponseMessage(HttpStatusCode.ServiceUnavailable)));
        await using var services = BuildServices(transport);
        using var client = CreateClient(services);

        using var response = await client.GetAsync("api/v1/products", TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.ServiceUnavailable, response.StatusCode);
        Assert.Equal(3, transport.RequestCount);

        await Assert.ThrowsAsync<BrokenCircuitException>(() => client.GetAsync("api/v1/products", TestContext.Current.CancellationToken));
        Assert.Equal(3, transport.RequestCount);
    }

    [Fact]
    public async Task OpenCircuitStillFallsBackToTheLocalCatalog()
    {
        var transport = new StubHandler((_, _) => Task.FromResult(new HttpResponseMessage(HttpStatusCode.InternalServerError)));
        await using var services = BuildServices(transport);
        var client = new ProductCatalogClient(CreateClient(services), new LocalProductCatalogFallback());

        Assert.Equal(4, (await client.GetProductsAsync(TestContext.Current.CancellationToken)).Count);
        Assert.Equal(4, (await client.GetProductsAsync(TestContext.Current.CancellationToken)).Count);
        Assert.Equal(3, transport.RequestCount);
    }

    [Fact]
    public async Task ResilienceLogsDoNotIncludeTheRequestUrlOrQuery()
    {
        var logger = new RecordingLoggerProvider();
        var transport = new StubHandler((_, _) => throw new HttpRequestException("connection refused"));
        await using var services = BuildServices(transport, logging => logging.AddProvider(logger));
        using var client = CreateClient(services);

        await Assert.ThrowsAsync<HttpRequestException>(() =>
            client.GetAsync("api/v1/products/eligible?propertyValue=SYNTHETIC_PRIVATE_VALUE", TestContext.Current.CancellationToken));

        Assert.NotEmpty(logger.Messages);
        Assert.DoesNotContain(logger.Messages, message => message.Contains("SYNTHETIC_PRIVATE_VALUE", StringComparison.Ordinal));
        Assert.DoesNotContain(logger.Messages, message => message.Contains("products.test", StringComparison.Ordinal));
    }

    [Fact]
    public async Task ServiceTimeoutsOpenTheCircuitButCallerCancellationDoesNot()
    {
        var transport = new StubHandler(async (_, token) =>
        {
            await Task.Delay(Timeout.InfiniteTimeSpan, token);
            return new HttpResponseMessage(HttpStatusCode.OK);
        });
        await using var services = BuildServices(transport, requestBudget: TimeSpan.FromSeconds(5), attemptTimeout: TimeSpan.FromMilliseconds(50));
        using var client = CreateClient(services);

        for (var index = 0; index < 3; index++)
        {
            using var callerCancellation = new CancellationTokenSource(TimeSpan.FromMilliseconds(5));
            await Assert.ThrowsAnyAsync<OperationCanceledException>(() => client.GetAsync("api/v1/products", callerCancellation.Token));
        }
        Assert.Equal(3, transport.RequestCount);

        // Caller cancellation did not count: the circuit is still closed and the next call reaches the service.
        await Assert.ThrowsAsync<TimeoutRejectedException>(() => client.GetAsync("api/v1/products", TestContext.Current.CancellationToken));
        Assert.Equal(6, transport.RequestCount);

        // Three timed-out attempts opened the circuit.
        await Assert.ThrowsAsync<BrokenCircuitException>(() => client.GetAsync("api/v1/products", TestContext.Current.CancellationToken));
        Assert.Equal(6, transport.RequestCount);
    }

    private static ServiceProvider BuildServices(
        HttpMessageHandler transport,
        Action<ILoggingBuilder>? logging = null,
        TimeSpan? requestBudget = null,
        TimeSpan? attemptTimeout = null)
    {
        var services = new ServiceCollection();
        services.AddLogging(builder => logging?.Invoke(builder));
        services.AddTransient<ResponseBufferingHandler>();
        services.AddHttpClient("products", client =>
            {
                client.BaseAddress = new Uri("http://products.test/");
                client.Timeout = Timeout.InfiniteTimeSpan;
            })
            .ConfigurePrimaryHttpMessageHandler(() => transport)
            .AddProductServiceResilience(requestBudget, attemptTimeout);
        return services.BuildServiceProvider();
    }

    private static HttpClient CreateClient(ServiceProvider services) =>
        services.GetRequiredService<IHttpClientFactory>().CreateClient("products");

    private sealed class RecordingLoggerProvider : ILoggerProvider, ILogger
    {
        public List<string> Messages { get; } = [];
        public ILogger CreateLogger(string categoryName) => this;
        public IDisposable? BeginScope<TState>(TState state) where TState : notnull => null;
        public bool IsEnabled(LogLevel logLevel) => true;
        public void Log<TState>(LogLevel logLevel, EventId eventId, TState state, Exception? exception, Func<TState, Exception?, string> formatter)
        {
            lock (Messages) Messages.Add(formatter(state, exception) + exception);
        }
        public void Dispose() { }
    }

    private sealed class StubHandler(
        Func<HttpRequestMessage, CancellationToken, Task<HttpResponseMessage>> send) : HttpMessageHandler
    {
        private int requestCount;
        public int RequestCount => requestCount;

        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            Interlocked.Increment(ref requestCount);
            return send(request, cancellationToken);
        }
    }
}
