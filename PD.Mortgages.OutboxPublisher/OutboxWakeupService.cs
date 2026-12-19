using Azure.Messaging.ServiceBus;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;

namespace PD.Mortgages.OutboxPublisher;

internal sealed class OutboxWakeupService(
    SubmissionOutboxPublisher publisher,
    ServiceBusClient client,
    IConfiguration configuration,
    ILogger<OutboxWakeupService> logger) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        await using var sender = client.CreateSender(configuration["Notifications:QueueName"]!);
        await using var processor = client.CreateProcessor(configuration["OutboxPublisher:WakeQueueName"]!, new ServiceBusProcessorOptions
        {
            AutoCompleteMessages = false,
            MaxConcurrentCalls = 1,
            MaxAutoLockRenewalDuration = TimeSpan.FromMinutes(10)
        });
        processor.ProcessMessageAsync += async args =>
        {
            try
            {
                await ProcessWakeupAsync(args, token => publisher.PublishBatchAsync(sender, token));
            }
            catch (SqlException exception)
            {
                logger.LogError(exception, "Outbox SQL is unavailable; the wake-up message will be retried.");
                await Task.Delay(TimeSpan.FromSeconds(20), args.CancellationToken);
                throw;
            }
        };
        processor.ProcessErrorAsync += args =>
        {
            logger.LogError(args.Exception, "Outbox wake-up processing failed at {ErrorSource}.", args.ErrorSource);
            return Task.CompletedTask;
        };
        await processor.StartProcessingAsync(stoppingToken);
        try
        {
            await Task.Delay(Timeout.InfiniteTimeSpan, stoppingToken);
        }
        catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested) { }
        await processor.StopProcessingAsync(CancellationToken.None);
    }

    internal static async Task ProcessWakeupAsync(
        ProcessMessageEventArgs args, Func<CancellationToken, Task<int>> publishBatch)
    {
        await SubmissionOutboxPublisher.DrainAsync(publishBatch, args.CancellationToken);
        await args.CompleteMessageAsync(args.Message, args.CancellationToken);
    }
}
