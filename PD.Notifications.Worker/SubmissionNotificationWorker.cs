using Azure.Messaging.ServiceBus;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using PD.Mortgages.Events;
using System.Text.Json;

namespace PD.Notifications.Worker;

internal sealed class SubmissionNotificationWorker(
    IServiceScopeFactory scopes,
    ServiceBusClient client,
    IConfiguration configuration,
    ILogger<SubmissionNotificationWorker> logger) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        await using var processor = client.CreateProcessor(configuration["Notifications:QueueName"]!, new ServiceBusProcessorOptions
        {
            AutoCompleteMessages = false,
            MaxConcurrentCalls = 1
        });
        processor.ProcessMessageAsync += ProcessMessageAsync;
        processor.ProcessErrorAsync += args =>
        {
            logger.LogError(args.Exception, "Service Bus notification processing failed at {ErrorSource}.", args.ErrorSource);
            return Task.CompletedTask;
        };
        while (!stoppingToken.IsCancellationRequested)
        {
            try
            {
                await processor.StartProcessingAsync(stoppingToken);
                break;
            }
            catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested)
            {
                return;
            }
            catch (Exception exception)
            {
                logger.LogError(exception, "Could not start the notification worker; it will be retried.");
                await Task.Delay(TimeSpan.FromSeconds(30), stoppingToken);
            }
        }
        try
        {
            await Task.Delay(Timeout.InfiniteTimeSpan, stoppingToken);
        }
        catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested) { }
        await processor.StopProcessingAsync(CancellationToken.None);
    }

    internal async Task ProcessMessageAsync(ProcessMessageEventArgs args)
    {
        if (!SubmissionMessage.TryRead(args.Message.Body, args.Message.MessageId, out var message))
        {
            logger.LogWarning("Dead-lettering an invalid submission notification message.");
            await args.DeadLetterMessageAsync(args.Message, "InvalidSubmissionEvent", "Unsupported or invalid event.", args.CancellationToken);
            return;
        }

        await using var scope = scopes.CreateAsyncScope();
        if (configuration["Notifications:Mode"] == "resend")
        {
            await SendEmailAsync(args, message!, scope.ServiceProvider);
            return;
        }
        var store = scope.ServiceProvider.GetRequiredService<SimulatedNotificationStore>();
        bool inserted;
        try
        {
            inserted = await store.RecordAsync(message!, args.CancellationToken);
        }
        catch (InvalidDataException)
        {
            logger.LogError("Submission event {EventId} conflicts with an existing simulated notification.", message!.EventId);
            await args.DeadLetterMessageAsync(args.Message, "ConflictingSubmissionEvent", "Event ID already belongs to another application.", args.CancellationToken);
            return;
        }
        catch (EmailDeliveryPendingException)
        {
            logger.LogWarning("Submission event {EventId} has an unresolved email attempt; simulation cannot replace it.", message!.EventId);
            await args.DeadLetterMessageAsync(args.Message, "EmailReview", "Investigate the unresolved email before replay.", args.CancellationToken);
            return;
        }
        if (inserted)
            logger.LogInformation("Simulated notification recorded for submission event {EventId}; no email was sent.", message!.EventId);
        await args.CompleteMessageAsync(args.Message, args.CancellationToken);
    }

    private async Task SendEmailAsync(ProcessMessageEventArgs args, SubmissionMessage message, IServiceProvider services)
    {
        var store = services.GetRequiredService<EmailDeliveryStore>();
        var sender = services.GetRequiredService<ResendEmailSender>();
        var options = services.GetRequiredService<ResendOptions>();
        for (var attempt = 0; attempt < 3; attempt++)
        {
            Reservation reservation;
            try
            {
                reservation = await store.ReserveAsync(message, sender.PayloadHash, options.DailyLimit, DateTime.UtcNow, args.CancellationToken);
            }
            catch (InvalidDataException)
            {
                logger.LogError("Submission event {EventId} conflicts with an existing email delivery.", message.EventId);
                await args.DeadLetterMessageAsync(args.Message, "ConflictingSubmissionEvent", "Event ID already belongs to another application.", args.CancellationToken);
                return;
            }
            if (reservation.Status is ReservationStatus.Accepted or ReservationStatus.Simulated)
            {
                await args.CompleteMessageAsync(args.Message, args.CancellationToken);
                return;
            }
            if (reservation.Status != ReservationStatus.Ready)
            {
                logger.LogWarning("Email for submission event {EventId} requires attention: {Status}.", message.EventId, reservation.Status);
                await args.DeadLetterMessageAsync(args.Message, $"Email{reservation.Status}", "Email delivery requires operator investigation.", args.CancellationToken);
                return;
            }

            SendResult result;
            try
            {
                result = await sender.SendAsync(message, args.CancellationToken);
            }
            catch (Exception exception) when (exception is HttpRequestException or JsonException or InvalidDataException ||
                exception is OperationCanceledException && !args.CancellationToken.IsCancellationRequested)
            {
                logger.LogWarning("Resend request for submission event {EventId} failed or had an uncertain outcome.", message.EventId);
                result = new(SendStatus.Retry);
            }
            await store.FinishAsync(message.EventId, reservation.LeaseId, result.MessageId, args.CancellationToken);
            if (result.Status == SendStatus.Accepted)
            {
                logger.LogInformation("Resend accepted email for submission event {EventId}; inbox delivery is not confirmed.", message.EventId);
                await args.CompleteMessageAsync(args.Message, args.CancellationToken);
                return;
            }
            if (result.Status is SendStatus.QuotaExceeded or SendStatus.Rejected)
            {
                logger.LogWarning("Resend did not accept submission event {EventId}: {Status}.", message.EventId, result.Status);
                await args.DeadLetterMessageAsync(args.Message, $"Resend{result.Status}", "Review provider configuration or quota before replay.", args.CancellationToken);
                return;
            }
            if (attempt < 2)
            {
                var delay = result.RetryAfter ?? TimeSpan.FromSeconds(Math.Pow(2, attempt + 1));
                if (delay > TimeSpan.FromSeconds(15))
                    break;
                await Task.Delay(delay < TimeSpan.Zero ? TimeSpan.Zero : delay, args.CancellationToken);
            }
        }
        logger.LogWarning("Resend retries exhausted for submission event {EventId}; the outcome may be uncertain.", message.EventId);
        await args.DeadLetterMessageAsync(args.Message, "ResendUncertain", "Investigate before replaying an uncertain send.", args.CancellationToken);
    }
}
