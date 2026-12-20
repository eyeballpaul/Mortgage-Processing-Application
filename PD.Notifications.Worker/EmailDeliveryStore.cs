using PD.Notifications.Persistence;
using System.Data;
using Microsoft.EntityFrameworkCore;
using PD.Mortgages.Events;

namespace PD.Notifications.Worker;

internal enum ReservationStatus { Ready, Accepted, Simulated, Busy, Review, QuotaExceeded }
internal sealed record Reservation(ReservationStatus Status, Guid LeaseId);

internal sealed class EmailDeliveryStore(NotificationsDbContext db)
{
    public async Task<Reservation> ReserveAsync(
        SubmissionMessage message, string payloadHash, int dailyLimit, DateTime now, CancellationToken cancellationToken)
    {
        db.ChangeTracker.Clear();
        await using var transaction = await db.Database.BeginTransactionAsync(IsolationLevel.Serializable, cancellationToken);
        var simulation = await db.SimulatedNotifications
            .FromSql($"SELECT * FROM [SimulatedNotifications] WITH (UPDLOCK, HOLDLOCK) WHERE [EventId] = {message.EventId}")
            .SingleOrDefaultAsync(cancellationToken);
        if (simulation is not null)
        {
            if (simulation.ApplicationId != message.ApplicationId)
                throw new InvalidDataException("Submission event ID conflicts with an existing simulation.");
            return new(ReservationStatus.Simulated, Guid.Empty);
        }
        var delivery = await db.EmailDeliveries
            .FromSql($"SELECT * FROM [EmailDeliveries] WITH (UPDLOCK, HOLDLOCK) WHERE [EventId] = {message.EventId}")
            .SingleOrDefaultAsync(cancellationToken);
        if (delivery is not null)
        {
            if (delivery.ApplicationId != message.ApplicationId)
                throw new InvalidDataException("Submission event ID conflicts with an existing email delivery.");
            if (delivery.ProviderMessageId is not null)
                return new(ReservationStatus.Accepted, Guid.Empty);
            if (delivery.PayloadHash != payloadHash || now - delivery.FirstAttemptAtUtc >= TimeSpan.FromHours(23))
                return new(ReservationStatus.Review, Guid.Empty);
            if (delivery.LeaseUntilUtc > now)
                return new(ReservationStatus.Busy, Guid.Empty);
        }

        var day = DateOnly.FromDateTime(now);
        var usage = await db.EmailDailyUsage
            .FromSql($"SELECT * FROM [EmailDailyUsage] WITH (UPDLOCK, HOLDLOCK) WHERE [DayUtc] = {day}")
            .SingleOrDefaultAsync(cancellationToken);
        if (usage?.Attempts >= dailyLimit)
            return new(ReservationStatus.QuotaExceeded, Guid.Empty);
        if (usage is null)
        {
            usage = new EmailDailyUsage { DayUtc = day };
            db.EmailDailyUsage.Add(usage);
        }
        usage.Attempts++;
        if (delivery is null)
        {
            delivery = new EmailDeliveryRecord
            {
                EventId = message.EventId,
                ApplicationId = message.ApplicationId,
                PayloadHash = payloadHash,
                FirstAttemptAtUtc = now
            };
            db.EmailDeliveries.Add(delivery);
        }
        var leaseId = Guid.NewGuid();
        delivery.LeaseId = leaseId;
        delivery.LeaseUntilUtc = now.AddMinutes(2);
        await db.SaveChangesAsync(cancellationToken);
        await transaction.CommitAsync(cancellationToken);
        return new(ReservationStatus.Ready, leaseId);
    }

    public async Task FinishAsync(Guid eventId, Guid leaseId, string? providerMessageId, CancellationToken cancellationToken)
    {
        var updated = await db.EmailDeliveries
            .Where(item => item.EventId == eventId && item.LeaseId == leaseId && item.ProviderMessageId == null)
            .ExecuteUpdateAsync(setters => setters
                .SetProperty(item => item.ProviderMessageId, providerMessageId)
                .SetProperty(item => item.LeaseId, (Guid?)null)
                .SetProperty(item => item.LeaseUntilUtc, (DateTime?)null), cancellationToken);
        if (updated != 1)
            throw new InvalidOperationException("The email delivery lease was lost; the outcome requires investigation.");
        db.ChangeTracker.Clear();
    }
}
