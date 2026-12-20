using PD.Mortgages.Abstractions.Models;
using PD.Mortgages.Abstractions.Security;
using PD.Mortgages.Domain.Types.Enums;

namespace PD.Mortgages.Abstractions.Services;

public sealed record DocumentAnalysisResult(
    MortgageDocumentType Type,
    IReadOnlyDictionary<string, string> Values,
    string ClassifierId,
    double Confidence);

public interface IDocumentAnalysisEngine
{
    Task<DocumentAnalysisResult> AnalyzeAsync(string fileName, byte[] contents, CancellationToken cancellationToken = default);
}

public sealed class DocumentAnalysisUnavailableException : Exception
{
    public DocumentAnalysisUnavailableException(string message) : base(message) { }
}
