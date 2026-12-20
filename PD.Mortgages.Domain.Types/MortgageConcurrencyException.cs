namespace PD.Mortgages.Domain.Types;

/// <summary>
/// Raised when a mortgage application was changed by someone else between being read and being saved.
/// </summary>
public sealed class MortgageConcurrencyException : Exception
{
    public const string ConflictMessage = "This application was changed elsewhere. Reload it before saving your changes.";

    public MortgageConcurrencyException() : base(ConflictMessage) { }
    public MortgageConcurrencyException(Exception innerException) : base(ConflictMessage, innerException) { }
}
