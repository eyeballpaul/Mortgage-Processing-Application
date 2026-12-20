using PD.Mortgages.Domain.Events;
using PD.Mortgages.Events;

namespace PD.Mortgages.Infrastructure.Persistence;

/// <summary>
/// Maps domain events to the integration messages stored in the outbox. The outbox row ID doubles as the
/// message ID so the broker and consumers can de-duplicate redelivery.
/// </summary>
internal static class OutboxMessages
{
    public static MortgageOutboxRecord ToRecord(MortgageApplicationEvent domainEvent)
    {
        var id = Guid.NewGuid();
        var occurredAtUtc = DateTime.SpecifyKind(domainEvent.OccurredAtUtc, DateTimeKind.Utc);
        var (eventType, payload) = domainEvent switch
        {
            ApplicationSubmitted submitted => (SubmissionMessage.Type,
                new SubmissionMessage(id, submitted.ApplicationId, SubmissionMessage.Type, 1, occurredAtUtc).Serialize()),
            _ => throw new NotSupportedException($"Domain event '{domainEvent.GetType().Name}' has no outbox message mapping.")
        };
        return new MortgageOutboxRecord
        {
            Id = id,
            ApplicationId = domainEvent.ApplicationId,
            EventType = eventType,
            Payload = payload,
            OccurredAtUtc = occurredAtUtc
        };
    }
}
