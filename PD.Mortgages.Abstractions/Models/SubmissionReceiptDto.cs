using PD.Mortgages.Abstractions.Security;
using PD.Mortgages.Abstractions.Services;
namespace PD.Mortgages.Abstractions.Models;

/// <summary>Confirms submission without exposing the application details.</summary>
public sealed record SubmissionReceiptDto(Guid Reference, DateTimeOffset SubmittedAt);
