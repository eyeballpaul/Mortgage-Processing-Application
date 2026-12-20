using Azure.Messaging.ServiceBus;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;
using PD.Mortgages.Infrastructure.Persistence;

namespace PD.Mortgages.OutboxPublisher;

internal sealed class SubmissionOutboxPublisher(
    IServiceScopeFactory scopes,
    TimeProvider clock,
    ILogger<SubmissionOutboxPublisher> logger)
{
    private static readonly TimeSpan LeaseDuration = TimeSpan.FromMinutes(5);

    internal static async Task<int> DrainAsync(
        Func<CancellationToken, Task<int>> publishBatch, CancellationToken cancellationToken)
    {
        var total = 0;
        int published;
        do
        {
            published = await publishBatch(cancellationToken);
            total += published;
        } while (published > 0);
        return total;
    }

    public async Task<int> PublishBatchAsync(ServiceBusSender sender, CancellationToken cancellationToken)
    {
        await using var scope = scopes.CreateAsyncScope();
        var db = scope.ServiceProvider.GetRequiredService<MortgageDbContext>();
        var now = clock.GetUtcNow().UtcDateTime;
        var candidates = await db.Outbox.AsNoTracking()
            .Where(item => item.PublishedAtUtc == null && (item.LeaseUntilUtc == null || item.LeaseUntilUtc < now))
            .OrderBy(item => item.OccurredAtUtc)
            .Take(50)
            .ToListAsync(cancellationToken);

        var publishedCount = 0;
        foreach (var item in candidates)
        {
            now = clock.GetUtcNow().UtcDateTime;
            var leaseId = Guid.NewGuid();
            var claimed = await db.Outbox
                .Where(entry => entry.Id == item.Id && entry.PublishedAtUtc == null &&
                    (entry.LeaseUntilUtc == null || entry.LeaseUntilUtc < now))
                .ExecuteUpdateAsync(update => update
                    .SetProperty(entry => entry.LeaseId, leaseId)
                    .SetProperty(entry => entry.LeaseUntilUtc, now + LeaseDuration), cancellationToken);
            if (claimed == 0) continue;

            // The payload was serialised when the event was raised; the publisher is agnostic to event types.
            await sender.SendMessageAsync(new ServiceBusMessage(item.Payload)
            {
                MessageId = item.Id.ToString("D"),
                ContentType = "application/json",
                Subject = item.EventType
            }, cancellationToken);

            var publishedAt = clock.GetUtcNow().UtcDateTime;
            var marked = await db.Outbox.Where(entry => entry.Id == item.Id && entry.LeaseId == leaseId && entry.PublishedAtUtc == null)
                .ExecuteUpdateAsync(update => update
                    .SetProperty(entry => entry.PublishedAtUtc, publishedAt)
                    .SetProperty(entry => entry.LeaseId, (Guid?)null)
                    .SetProperty(entry => entry.LeaseUntilUtc, (DateTime?)null), cancellationToken);
            if (marked == 0)
                logger.LogWarning("Outbox lease expired for event {EventId}; duplicate delivery is possible.", item.Id);
            else
                publishedCount++;
        }

        return publishedCount;
    }
}
