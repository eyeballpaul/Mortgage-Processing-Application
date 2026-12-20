using PD.Mortgages.Abstractions.Models;
using PD.Mortgages.Abstractions.Security;
namespace PD.Mortgages.Abstractions.Services;

public sealed record DocumentUploadValidationResult(
    string? ErrorMessage,
    string? SafeFileName,
    byte[]? Contents)
{
    public bool IsValid => ErrorMessage is null && SafeFileName is not null && Contents is not null;

    public static DocumentUploadValidationResult Invalid(string message) => new(message, null, null);
}
