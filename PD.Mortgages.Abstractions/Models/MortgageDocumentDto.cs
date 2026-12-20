using PD.Mortgages.Abstractions.Security;
using PD.Mortgages.Abstractions.Services;
using PD.Mortgages.Domain.Types.Enums;

namespace PD.Mortgages.Abstractions.Models;

public sealed record MortgageDocumentDto(
    Guid Id,
    string FileName,
    long SizeInBytes,
    DateTime UploadedAtUtc)
{
    public MortgageDocumentType? ClassifiedType { get; init; }
    public bool IsVerified { get; init; }
}
