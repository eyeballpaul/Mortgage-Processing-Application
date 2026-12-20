using PD.Mortgages.Abstractions.Security;
using PD.Mortgages.Abstractions.Services;
namespace PD.Mortgages.Abstractions.Models;

public sealed record MortgageApplicationAuditEntryDto(DateTime RecordedAtUtc, string ActorId, string Action)
{
    public string? ActorDisplayName { get; init; }
}

public sealed record MortgageApplicationAuditPageDto(
    IReadOnlyList<MortgageApplicationAuditEntryDto> Events,
    int TotalCount,
    int Page,
    int PageSize,
    int TotalPages);
