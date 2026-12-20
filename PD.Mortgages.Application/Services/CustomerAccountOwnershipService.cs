using PD.Mortgages.Abstractions.Services;
using PD.Mortgages.Abstractions.Security;
using PD.Mortgages.Application.Security;
using PD.Mortgages.Abstractions.Models;
using PD.Mortgages.Domain.Repositories;
using PD.Mortgages.Domain.Types.Enums;

namespace PD.Mortgages.Application.Services;

public sealed class CustomerAccountOwnershipService(
    IMortgageApplicationRepository repository,
    IMortgageApplicationAuditRepository auditRepository,
    IApplicationActor actor) : ICustomerAccountService
{
    public Task TransferAsync(Guid applicationId, CancellationToken cancellationToken = default) =>
        TransferCoreAsync(applicationId, null, cancellationToken);

    public Task TransferAsync(Guid applicationId, long expectedVersion, CancellationToken cancellationToken = default) =>
        TransferCoreAsync(applicationId, expectedVersion, cancellationToken);

    public async Task<IReadOnlyList<MortgageApplicationDto>> ListAsync(CancellationToken cancellationToken = default)
    {
        var customer = RequireCustomer();
        if (repository is not IMortgageCustomerAccountsRepository accounts)
            throw new InvalidOperationException("The application store does not support customer accounts.");
        var applications = await accounts.FindByOwnerAsync(customer.AccountId!, cancellationToken);
        return applications.Select(MortgageApplicationService.Map).ToList();
    }

    private async Task TransferCoreAsync(Guid applicationId, long? expectedVersion, CancellationToken cancellationToken)
    {
        var customer = RequireCustomer();
        var sessionId = customer.SessionId;
        var accountId = customer.AccountId;
        if (string.IsNullOrWhiteSpace(sessionId) || string.IsNullOrWhiteSpace(accountId))
            throw new UnauthorizedAccessException("An authenticated customer and active session are required.");

        var application = await repository.GetByIdAsync(applicationId, cancellationToken)
            ?? throw new KeyNotFoundException("The application was not found.");
        if (string.Equals(application.OwnerId, accountId, StringComparison.Ordinal))
            return;
        if (application.Status != ApplicationStatus.InProgress)
            throw new UnauthorizedAccessException("The application cannot be linked.");
        if (!string.Equals(application.OwnerId, sessionId, StringComparison.Ordinal))
            throw new UnauthorizedAccessException("The application is not available in this session.");
        if (expectedVersion is not null && application.Version != expectedVersion)
            throw new MortgageConcurrencyException();

        if (application.AuditTrail.Count > 0)
        {
            await auditRepository.AppendLegacyAsync(application.Id, application.AuditTrail.ToList(), cancellationToken);
            application.ClearAuditTrail();
        }

        application.TransferOwner(sessionId, accountId);
        application.RecordAudit(accountId, "Draft linked to customer account");
        var audit = application.AuditTrail.Last();
        application.ClearAuditTrail();
        try
        {
            await repository.UpdateAsync(application, audit, cancellationToken);
        }
        catch (InvalidOperationException exception) when (exception.Message == MortgageConcurrencyException.ConflictMessage)
        {
            throw new MortgageConcurrencyException(exception);
        }
    }

    private ICustomerAccountActor RequireCustomer()
    {
        if (actor is not ICustomerAccountActor customer || !customer.IsAuthenticated || customer.IsStaff ||
            string.IsNullOrWhiteSpace(customer.AccountId) ||
            !string.Equals(customer.SubjectId, customer.AccountId, StringComparison.Ordinal))
            throw new UnauthorizedAccessException("An authenticated customer is required.");
        return customer;
    }
}
