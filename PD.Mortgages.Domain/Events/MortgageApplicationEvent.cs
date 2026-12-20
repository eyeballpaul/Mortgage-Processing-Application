namespace PD.Mortgages.Domain.Events;

/// <summary>
/// A fact raised by the <c>MortgageApplication</c> aggregate that other systems may need to know about.
/// Events are buffered on the aggregate and written to the outbox in the same transaction as the aggregate.
/// </summary>
public abstract record MortgageApplicationEvent(Guid ApplicationId, DateTime OccurredAtUtc);

public sealed record ApplicationSubmitted(Guid ApplicationId, DateTime OccurredAtUtc)
    : MortgageApplicationEvent(ApplicationId, OccurredAtUtc);
