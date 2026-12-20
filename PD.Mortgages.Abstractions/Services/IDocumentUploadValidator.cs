using PD.Mortgages.Abstractions.Models;
using PD.Mortgages.Abstractions.Security;
namespace PD.Mortgages.Abstractions.Services;

public interface IDocumentUploadValidator
{
    Task<DocumentUploadValidationResult> ValidateAsync(
        string? fileName,
        long fileLength,
        Stream? contents,
        int existingDocumentCount,
        long existingBytes,
        CancellationToken cancellationToken = default);
}
