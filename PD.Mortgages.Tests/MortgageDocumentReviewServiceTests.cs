using PD.Mortgages.Application.Security;
using PD.Mortgages.Application.Services;
using PD.Mortgages.Domain.Entities;
using PD.Mortgages.Domain.Types.Enums;
using PD.Mortgages.Infrastructure.Repositories;

namespace PD.Mortgages.Tests;

public sealed class MortgageDocumentReviewServiceTests
{
    [Fact]
    public async Task StaffReviewIsSavedAndAuditedWithoutRecordingValues()
    {
        var repository = new InMemoryMortgageApplicationRepository();
        var application = new MortgageApplication();
        var documentId = Guid.NewGuid();
        application.AddDocument(documentId, "document.pdf", 100);
        await repository.AddAsync(application, TestContext.Current.CancellationToken);
        var service = CreateService(repository, new TestActor("staff-1", true, true));

        await service.SetReviewAsync(application.Id, documentId, MortgageDocumentType.ProofOfIncome,
            new Dictionary<string, string> { ["GrossPay"] = "3000" }, application.Version, TestContext.Current.CancellationToken);
        var reviews = await service.GetReviewsAsync(application.Id, TestContext.Current.CancellationToken);
        await service.SetVerificationAsync(application.Id, documentId, true, reviews.ApplicationVersion, TestContext.Current.CancellationToken);
        var verified = await service.GetReviewsAsync(application.Id, TestContext.Current.CancellationToken);
        Assert.Equal("staff-1", Assert.Single(verified.Reviews).VerifiedBy);
        var audit = await repository.AuditRepository.GetPageAsync(application.Id, 1, 25, TestContext.Current.CancellationToken);
        Assert.Contains(audit.Events, entry => entry.Action == "Document verified");
        Assert.Contains(audit.Events, entry => entry.Action == "Document review updated");
        Assert.DoesNotContain(audit.Events, entry => entry.Action.Contains("3000"));
    }

    [Fact]
    public async Task NonStaffAndStaleUpdatesAreRejected()
    {
        var repository = new InMemoryMortgageApplicationRepository();
        var application = new MortgageApplication();
        var documentId = Guid.NewGuid();
        application.AddDocument(documentId, "document.pdf", 100);
        await repository.AddAsync(application, TestContext.Current.CancellationToken);
        var customer = CreateService(repository, new TestActor("customer", true, false));
        await Assert.ThrowsAsync<UnauthorizedAccessException>(() =>
            customer.GetReviewsAsync(application.Id, TestContext.Current.CancellationToken));

        var staff = CreateService(repository, new TestActor("staff-1", true, true));
        await Assert.ThrowsAsync<MortgageConcurrencyException>(() =>
            staff.SetReviewAsync(application.Id, documentId, MortgageDocumentType.ProofOfAddress,
                new Dictionary<string, string>(), application.Version - 1, TestContext.Current.CancellationToken));
        Assert.Empty((await staff.GetReviewsAsync(application.Id, TestContext.Current.CancellationToken)).Reviews);
    }

    private static MortgageDocumentReviewService CreateService(InMemoryMortgageApplicationRepository repository, IApplicationActor actor) =>
        new(repository, repository.AuditRepository, repository, actor);

    private sealed record TestActor(string? SubjectId, bool IsAuthenticated, bool IsStaff) : IApplicationActor;
}
