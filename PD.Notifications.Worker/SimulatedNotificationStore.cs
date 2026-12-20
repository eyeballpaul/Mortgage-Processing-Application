using PD.Notifications.Persistence;
using System.Data;
using Microsoft.EntityFrameworkCore;
using PD.Mortgages.Events;

namespace PD.Notifications.Worker;

internal sealed class SimulatedNotificationStore(NotificationsDbContext db)
{
    public async Task<bool> RecordAsync(SubmissionMessage message, CancellationToken cancellationToken)
    {
        await using var transaction = await db.Database.BeginTransactionAsync(IsolationLevel.Serializable, cancellationToken);
        var existing = await db.SimulatedNotifications
            .FromSql($"SELECT * FROM [SimulatedNotifications] WITH (UPDLOCK, HOLDLOCK) WHERE [EventId] = {message.EventId}")
            .SingleOrDefaultAsync(cancellationToken);
        if (existing is not null)
        {
            if (existing.ApplicationId != message.ApplicationId)
                throw new InvalidDataException("Event ID already belongs to another application.");
            return false;
        }
        var email = await db.EmailDeliveries
            .FromSql($"SELECT * FROM [EmailDeliveries] WITH (UPDLOCK, HOLDLOCK) WHERE [EventId] = {message.EventId}")
            .SingleOrDefaultAsync(cancellationToken);
        if (email is not null)
        {
            if (email.ApplicationId != message.ApplicationId)
                throw new InvalidDataException("Event ID already belongs to another application.");
            if (email.ProviderMessageId is null)
                throw new EmailDeliveryPendingException();
            return false;
        }
        var recordedAt = DateTime.UtcNow;
        db.SimulatedNotifications.Add(new SimulatedNotificationRecord
        {
            EventId = message.EventId,
            ApplicationId = message.ApplicationId,
            RecordedAtUtc = recordedAt
        });
        await db.SaveChangesAsync(cancellationToken);
        await transaction.CommitAsync(cancellationToken);
        return true;
    }
}

internal sealed class EmailDeliveryPendingException : Exception;
