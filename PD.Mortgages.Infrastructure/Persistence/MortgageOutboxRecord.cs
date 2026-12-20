namespace PD.Mortgages.Infrastructure.Persistence;

/// <summary>
/// One integration message awaiting publication. Written in the same transaction as the aggregate change
/// that raised it; leased and published by the outbox publisher.
/// </summary>
public sealed class MortgageOutboxRecord
{
    public Guid Id { get; set; }
    public Guid ApplicationId { get; set; }
    public string EventType { get; set; } = "";
    public string Payload { get; set; } = "";
    public DateTime OccurredAtUtc { get; set; }
    public DateTime? PublishedAtUtc { get; set; }
    public Guid? LeaseId { get; set; }
    public DateTime? LeaseUntilUtc { get; set; }
}
