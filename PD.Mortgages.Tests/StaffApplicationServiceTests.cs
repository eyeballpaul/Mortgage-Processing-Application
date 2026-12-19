using Microsoft.Extensions.Options;
using Microsoft.Extensions.Logging.Abstractions;
using PD.Mortgages.Application.Security;
using PD.Mortgages.Application.Services;
using PD.Mortgages.Domain.Entities;
using PD.Mortgages.Domain.Types.Enums;
using PD.Mortgages.Domain.Types;
using PD.Mortgages.Infrastructure.Persistence;
using PD.Mortgages.Infrastructure.Products;
using PD.Mortgages.Infrastructure.Repositories;
using PD.Mortgages.Infrastructure.Storage;

namespace PD.Mortgages.Tests;

public sealed class StaffApplicationServiceTests
{
    [Fact]
    public async Task StaffNamesAndApplicationReferencesSurvivePersistenceAndTransport()
    {
        var repository = new InMemoryMortgageApplicationRepository();
        var service = CreateService(repository, new TestApplicationActor("staff-42", true, true) { DisplayName = "Alex Example" });
        var created = await service.CreateForStaffAsync(TestContext.Current.CancellationToken);
        var reference = ApplicationReference.Format(created.Id);
        Assert.True(ApplicationReference.TryParse(reference.ToLowerInvariant(), out var parsed));
        Assert.Equal(created.Id, parsed);
        Assert.False(ApplicationReference.TryParse("M-ZZZZZ-ZZZZZ-ZZZZZ-ZZZZZ-ZZZZZ-Z", out _));
        var firstDemo = Guid.Parse("30e5a152-d2a3-4f3c-9001-000000000001");
        var secondDemo = Guid.Parse("30e5a152-d2a3-4f3c-9001-000000000002");
        Assert.NotEqual(ApplicationReference.Format(firstDemo), ApplicationReference.Format(secondDemo));
        Assert.True(ApplicationReference.TryParse(ApplicationReference.Format(firstDemo), out var demoId));
        Assert.Equal(firstDemo, demoId);
        var found = Assert.Single((await service.SearchForStaffAsync(reference, null, 1, 25, TestContext.Current.CancellationToken)).Applications);
        Assert.Equal("Alex Example", found.CreatedByEmployeeName);
        var mapped = PD.Mortgages.Application.Models.MortgageContractMapper.ToApplication(
            PD.Mortgages.Application.Models.MortgageContractMapper.ToContract(found));
        Assert.Equal("Alex Example", mapped.CreatedByEmployeeName);
        var audit = await service.GetAuditTrailForStaffAsync(created.Id, 1, 25, TestContext.Current.CancellationToken);
        var roundTripAudit = PD.Mortgages.Application.Models.MortgageContractMapper.ToApplication(
            PD.Mortgages.Application.Models.MortgageContractMapper.ToContract(audit));
        Assert.Equal("Alex Example", Assert.Single(roundTripAudit.Events).ActorDisplayName);
    }

    [Fact]
    public async Task StaffCanSearchApplicationsAndRecordsAuditEvents()
    {
        var repository = new InMemoryMortgageApplicationRepository();
        var service = CreateService(repository, new TestApplicationActor("staff-42", true, true));
        var created = await service.CreateForStaffAsync(TestContext.Current.CancellationToken);
        await service.SaveApplicantAsync(created.Id, "Jane", "Doe", "jane@example.com", "07123456789", created.Version, TestContext.Current.CancellationToken);
        await service.SaveQualificationAsync(created.Id, 300_000m, 30_000m, (await service.GetForStaffAsync(created.Id, TestContext.Current.CancellationToken)).Version, TestContext.Current.CancellationToken);

        var matching = await service.SearchForStaffAsync("jane@example.com", ApplicationStatus.InProgress, 1, 25, TestContext.Current.CancellationToken);
        var result = Assert.Single(matching.Applications);
        var details = await service.GetForStaffAsync(created.Id, TestContext.Current.CancellationToken);
        var audit = await service.GetAuditTrailForStaffAsync(created.Id, 1, 25, TestContext.Current.CancellationToken);

        Assert.Equal(1, matching.TotalCount);
        Assert.Equal(created.Id, result.Id);
        Assert.Equal("staff-42", details.CreatedByEmployeeId);
        Assert.Equal("Qualification updated", audit.Events[0].Action);
        Assert.Equal("Applicant details updated", audit.Events[1].Action);
        Assert.Equal("Application created by staff", audit.Events[2].Action);
        Assert.All(audit.Events, entry => Assert.Equal("staff-42", entry.ActorId));
    }

    [Fact]
    public async Task AuditHistoryReturnsOnlyRequestedPageInNewestFirstOrder()
    {
        var repository = new InMemoryMortgageApplicationRepository();
        var service = CreateService(repository, new TestApplicationActor("staff-42", true, true));
        var application = await service.CreateForStaffAsync(TestContext.Current.CancellationToken);
        for (var index = 0; index < 5; index++)
        {
            await service.SaveApplicantAsync(application.Id, "Jane", "Doe", $"jane{index}@example.com", "07123456789", (await service.GetForStaffAsync(application.Id, TestContext.Current.CancellationToken)).Version, TestContext.Current.CancellationToken);
        }

        var firstPage = await service.GetAuditTrailForStaffAsync(application.Id, 1, 2, TestContext.Current.CancellationToken);
        var secondPage = await service.GetAuditTrailForStaffAsync(application.Id, 2, 2, TestContext.Current.CancellationToken);

        Assert.Equal(6, firstPage.TotalCount);
        Assert.Equal(3, firstPage.TotalPages);
        Assert.Equal(2, firstPage.Events.Count);
        Assert.Equal(2, secondPage.Events.Count);
        Assert.Equal(1, firstPage.Page);
        Assert.Equal(2, secondPage.Page);
        Assert.All(firstPage.Events, entry => Assert.Equal("Applicant details updated", entry.Action));
        Assert.DoesNotContain(secondPage.Events, firstPage.Events.Contains);
    }

    [Fact]
    public async Task StaffAuditHistoryMigratesLegacyEventsFromApplicationRecord()
    {
        var repository = new InMemoryMortgageApplicationRepository();
        var application = MortgageApplication.CreateForEmployee("staff-42");
        application.RecordAudit("staff-42", "Legacy event");
        await repository.AddAsync(application, TestContext.Current.CancellationToken);
        var service = CreateService(repository, new TestApplicationActor("staff-42", true, true));

        var audit = await service.GetAuditTrailForStaffAsync(application.Id, 1, 25, TestContext.Current.CancellationToken);
        var repeatedAudit = await service.GetAuditTrailForStaffAsync(application.Id, 1, 25, TestContext.Current.CancellationToken);

        Assert.Equal("Legacy event", Assert.Single(audit.Events).Action);
        Assert.Equal(1, repeatedAudit.TotalCount);
    }

    [Fact]
    public async Task NonStaffCannotUseStaffQueries()
    {
        var service = CreateService(new InMemoryMortgageApplicationRepository(), new TestApplicationActor("customer-1", true, false));

        await Assert.ThrowsAsync<UnauthorizedAccessException>(() => service.SearchForStaffAsync(null, null, 1, 25, TestContext.Current.CancellationToken));
        await Assert.ThrowsAsync<UnauthorizedAccessException>(() => service.GetAuditTrailForStaffAsync(Guid.NewGuid(), 1, 25, TestContext.Current.CancellationToken));
        await Assert.ThrowsAsync<UnauthorizedAccessException>(() => service.CreateForStaffAsync(TestContext.Current.CancellationToken));
    }

    [Fact]
    public async Task StaffCreationRequiresAnEmployeeSubjectId()
    {
        var service = CreateService(
            new InMemoryMortgageApplicationRepository(),
            new TestApplicationActor(null, true, true));

        await Assert.ThrowsAsync<UnauthorizedAccessException>(() => service.CreateForStaffAsync(TestContext.Current.CancellationToken));
    }

    [Fact]
    public async Task StaffOperationsRequireAnAuthenticatedStaffActor()
    {
        var repository = new InMemoryMortgageApplicationRepository();
        var staff = CreateService(repository, new TestApplicationActor("staff-42", true, true));
        var application = await staff.CreateForStaffAsync(TestContext.Current.CancellationToken);
        var unauthenticated = CreateService(repository, new TestApplicationActor("staff-42", false, true));

        await Assert.ThrowsAsync<UnauthorizedAccessException>(() => unauthenticated.GetForStaffAsync(application.Id, TestContext.Current.CancellationToken));
        await Assert.ThrowsAsync<UnauthorizedAccessException>(() => unauthenticated.GetAsync(application.Id, TestContext.Current.CancellationToken));
        await Assert.ThrowsAsync<UnauthorizedAccessException>(() => unauthenticated.SaveQualificationAsync(application.Id, 300_000m, 30_000m, application.Version, TestContext.Current.CancellationToken));
    }

    [Fact]
    public async Task CustomerCreatedApplicationHasNoEmployeeCreator()
    {
        var service = CreateService(
            new InMemoryMortgageApplicationRepository(),
            new TestApplicationActor("customer-1", true, false));

        var application = await service.CreateAsync(TestContext.Current.CancellationToken);

        Assert.Null(application.CreatedByEmployeeId);
    }

    [Fact]
    public async Task CustomerCannotReadApplicationOwnedByAnotherActor()
    {
        var repository = new InMemoryMortgageApplicationRepository();
        var staffService = CreateService(repository, new TestApplicationActor("staff-42", true, true));
        var application = await staffService.CreateForStaffAsync(TestContext.Current.CancellationToken);
        var customerService = CreateService(repository, new TestApplicationActor("customer-1", true, false));

        await Assert.ThrowsAsync<UnauthorizedAccessException>(() => customerService.GetAsync(application.Id, TestContext.Current.CancellationToken));
    }

    [Fact]
    public async Task StaffSearchReturnsOnlyRequestedPageAndCorrectFilteredCount()
    {
        var repository = new InMemoryMortgageApplicationRepository();
        var service = CreateService(repository, new TestApplicationActor("staff-42", true, true));
        foreach (var email in new[] { "one@example.com", "two@example.com", "three@example.com" })
        {
            var application = await service.CreateForStaffAsync(TestContext.Current.CancellationToken);
            await service.SaveApplicantAsync(application.Id, "Test", "Applicant", email, "07123456789", application.Version, TestContext.Current.CancellationToken);
        }

        var firstPage = await service.SearchForStaffAsync(null, ApplicationStatus.InProgress, 1, 2, TestContext.Current.CancellationToken);
        var lastPage = await service.SearchForStaffAsync(null, ApplicationStatus.InProgress, 99, 2, TestContext.Current.CancellationToken);
        var filtered = await service.SearchForStaffAsync("two@example.com", ApplicationStatus.InProgress, 1, 2, TestContext.Current.CancellationToken);
        var byCreator = await service.SearchForStaffAsync("staff-42", ApplicationStatus.InProgress, 1, 25, TestContext.Current.CancellationToken);
        var noMatches = await service.SearchForStaffAsync("missing", ApplicationStatus.InProgress, 1, 25, TestContext.Current.CancellationToken);

        Assert.Equal(3, firstPage.TotalCount);
        Assert.Equal(2, firstPage.Applications.Count);
        Assert.Single(lastPage.Applications);
        Assert.Equal(2, lastPage.Page);
        Assert.Equal("two@example.com", Assert.Single(filtered.Applications).Email);
        Assert.Equal(3, byCreator.TotalCount);
        Assert.All(byCreator.Applications, item => Assert.Equal("staff-42", item.CreatedByEmployeeId));
        Assert.Equal(0, noMatches.TotalCount);
        Assert.Empty(noMatches.Applications);
    }

    [Fact]
    public async Task StaffCannotReadOrSearchCustomerDraft()
    {
        var repository = new InMemoryMortgageApplicationRepository();
        var customerService = CreateService(repository, new TestApplicationActor("session-1", false, false));
        var application = await customerService.CreateAsync(TestContext.Current.CancellationToken);
        var staffService = CreateService(repository, new TestApplicationActor("staff-42", true, true));

        await Assert.ThrowsAsync<KeyNotFoundException>(() => staffService.GetForStaffAsync(application.Id, TestContext.Current.CancellationToken));
        await Assert.ThrowsAsync<KeyNotFoundException>(() => staffService.GetAsync(application.Id, TestContext.Current.CancellationToken));
        await Assert.ThrowsAsync<KeyNotFoundException>(() => staffService.GetAuditTrailForStaffAsync(application.Id, 1, 25, TestContext.Current.CancellationToken));
        Assert.Empty((await staffService.SearchForStaffAsync(null, null, 1, 25, TestContext.Current.CancellationToken)).Applications);
    }

    private static MortgageApplicationService CreateService(InMemoryMortgageApplicationRepository repository, IApplicationActor actor) =>
        new(
            repository,
            repository.AuditRepository,
            new MockProductCatalogClient(new LocalProductCatalogFallback()),
            new TestEligibilityClient(),
            new InMemoryMortgageDocumentStorage(),
            actor,
            Options.Create(new MortgageWorkflowOptions()),
            new DocumentUploadValidator(),
            repository,
            NullLogger<MortgageApplicationService>.Instance);

    private sealed class TestApplicationActor(string? subjectId, bool isAuthenticated, bool isStaff) : IApplicationActor
    {
        public string? SubjectId { get; } = subjectId;
        public bool IsAuthenticated { get; } = isAuthenticated;
        public bool IsStaff { get; } = isStaff;
        public string? DisplayName { get; init; }
    }
}
