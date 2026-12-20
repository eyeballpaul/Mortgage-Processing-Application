using PD.Mortgages.Abstractions.Security;
using PD.Mortgages.Abstractions.Services;
using PD.Mortgages.Domain.Types.Enums;

namespace PD.Mortgages.Abstractions.Models;

public sealed record DecisionInPrincipleDto(
    DecisionInPrincipleOutcome Outcome,
    decimal RequestedLoanAmount,
    decimal? IndicativeMaximumBorrowing,
    DateTime AssessedAtUtc);
