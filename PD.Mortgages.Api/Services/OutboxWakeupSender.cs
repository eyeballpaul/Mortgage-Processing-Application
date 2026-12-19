using Azure.Identity;
using Azure.Messaging.ServiceBus;

namespace PD.Mortgages.Api.Services;

public sealed class OutboxWakeupSender : IAsyncDisposable
{
    private readonly ServiceBusClient? client;
    private readonly ServiceBusSender? sender;
    private readonly ILogger<OutboxWakeupSender> logger;

    public OutboxWakeupSender(IConfiguration configuration, ILogger<OutboxWakeupSender> logger)
    {
        this.logger = logger;
        var queue = configuration["OutboxPublisher:WakeQueueName"];
        if (string.IsNullOrWhiteSpace(queue))
            return;

        var serviceBusNamespace = configuration["Notifications:ServiceBusNamespace"]
            ?? throw new InvalidOperationException("Notifications:ServiceBusNamespace is required for outbox wake-ups.");
        client = new ServiceBusClient(serviceBusNamespace, new DefaultAzureCredential());
        sender = client.CreateSender(queue);
    }

    public async Task SignalAsync(CancellationToken cancellationToken)
    {
        if (sender is null)
            return;

        try
        {
            using var timeout = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
            timeout.CancelAfter(TimeSpan.FromSeconds(5));
            await sender.SendMessageAsync(new ServiceBusMessage("publish-outbox"), timeout.Token);
        }
        catch (Exception exception) when (exception is ServiceBusException or AuthenticationFailedException or
                                           TimeoutException or OperationCanceledException or HttpRequestException)
        {
            logger.LogError(exception, "Outbox wake-up failed after submission committed; pending events require reconciliation.");
        }
    }

    public async ValueTask DisposeAsync()
    {
        if (sender is not null)
            await sender.DisposeAsync();
        if (client is not null)
            await client.DisposeAsync();
    }
}
