using PD.Mortgages.Domain.Entities;
using PD.Mortgages.Domain.Types;
using PD.Mortgages.Domain.Types.Enums;
using PD.Mortgages.Infrastructure.Persistence;
using PD.Mortgages.Infrastructure.Repositories;
using PD.Mortgages.Infrastructure.Storage;

namespace PD.Mortgages.Tests;

public sealed class DurableStorageTests
{
    [Fact]
    public async Task InMemoryRepositoryRoundTripsApplicationStateAndOwner()
    {
        {
            var repository = new InMemoryMortgageApplicationRepository();
            var auditRepository = repository.AuditRepository;
            var application = MortgageApplication.CreateForEmployee("staff-42");
            application.AssignOwner("customer-123");
            application.UpdateQualification(300_000m, 30_000m);
            application.RecordConsents(true, "terms-1", "staff-42");
            application.AddDocument(Guid.NewGuid(), "identity.pdf", 128);
            application.RecordAudit("staff-42", "Application created");

            await repository.AddAsync(application, TestContext.Current.CancellationToken);
            var restored = await repository.GetByIdAsync(application.Id, TestContext.Current.CancellationToken);
            var auditPage = await auditRepository.GetPageAsync(application.Id, 1, 25, TestContext.Current.CancellationToken);
            var listed = await repository.SearchAsync(null, null, 1, 25, TestContext.Current.CancellationToken);

            Assert.NotNull(restored);
            Assert.Equal("customer-123", restored.OwnerId);
            Assert.Equal("staff-42", restored.CreatedByEmployeeId);
            Assert.Equal(300_000m, restored.PropertyValue);
            Assert.Single(restored.ConsentHistory);
            Assert.All(restored.ConsentHistory, consent => Assert.Equal("terms-1", consent.TermsVersion));
            Assert.Equal("identity.pdf", Assert.Single(restored.Documents).FileName);
            Assert.Equal("Application created", Assert.Single(auditPage.Events).Action);
            Assert.Equal(1, listed.TotalCount);
            Assert.Equal(application.Id, Assert.Single(listed.Applications).Id);
        }
    }

    [Fact]
    public async Task InMemoryAuditRepositoryPagesNewestFirst()
    {
        {
            var repository = new InMemoryMortgageApplicationAuditRepository();
            var applicationId = Guid.NewGuid();
            var events = Enumerable.Range(0, 31)
                .Select(index => new MortgageApplicationAuditEntry(DateTime.UtcNow.AddSeconds(index), "staff-42", $"Event {index}"))
                .ToList();

            foreach (var entry in events)
                await repository.AppendAsync(applicationId, entry, TestContext.Current.CancellationToken);
            var firstPage = await repository.GetPageAsync(applicationId, 1, 25, TestContext.Current.CancellationToken);
            var secondPage = await repository.GetPageAsync(applicationId, 2, 25, TestContext.Current.CancellationToken);

            Assert.Equal(31, firstPage.TotalCount);
            Assert.Equal(2, firstPage.TotalPages);
            Assert.Equal("Event 30", firstPage.Events[0].Action);
            Assert.Equal("Event 6", firstPage.Events[^1].Action);
            Assert.Equal(6, secondPage.Events.Count);
            Assert.Equal("Event 5", secondPage.Events[0].Action);
            Assert.Equal("Event 0", secondPage.Events[^1].Action);
        }
    }

    [Fact]
    public async Task InMemoryRepositoryRejectsAnUpdateBasedOnAStaleSnapshot()
    {
        var repository = new InMemoryMortgageApplicationRepository();
        var application = new MortgageApplication();
        await repository.AddAsync(application, TestContext.Current.CancellationToken);
        var firstCopy = await repository.GetByIdAsync(application.Id, TestContext.Current.CancellationToken);
        var staleCopy = await repository.GetByIdAsync(application.Id, TestContext.Current.CancellationToken);

        Assert.NotNull(firstCopy);
        Assert.NotNull(staleCopy);
        firstCopy.UpdateApplicant("Jane", "Doe", "jane@example.com", "07123456789");
        await repository.UpdateAsync(firstCopy, TestContext.Current.CancellationToken);
        staleCopy.UpdateQualification(300_000m, 30_000m);

        await Assert.ThrowsAsync<MortgageConcurrencyException>(() => repository.UpdateAsync(staleCopy, TestContext.Current.CancellationToken));
        var persisted = await repository.GetByIdAsync(application.Id, TestContext.Current.CancellationToken);
        Assert.Equal("Jane", persisted!.FirstName);
        Assert.Null(persisted.PropertyValue);
    }

    [Fact]
    public async Task InMemoryRepositoryAcceptsSeveralChangesBetweenSavesAndStoresEachAuditEntry()
    {
        var repository = new InMemoryMortgageApplicationRepository();
        var application = new MortgageApplication();
        await repository.AddAsync(application, TestContext.Current.CancellationToken);
        var loaded = await repository.GetByIdAsync(application.Id, TestContext.Current.CancellationToken);

        Assert.NotNull(loaded);
        loaded.UpdateApplicant("Jane", "Doe", "jane@example.com", "07123456789");
        loaded.RecordAudit("customer-1", "Applicant details updated");
        loaded.UpdateQualification(300_000m, 30_000m);
        loaded.RecordAudit("customer-1", "Qualification updated");
        Assert.Equal(loaded.PersistedVersion + 2, loaded.Version);

        await repository.UpdateAsync(loaded, TestContext.Current.CancellationToken);

        Assert.Equal(loaded.Version, loaded.PersistedVersion);
        var persisted = await repository.GetByIdAsync(application.Id, TestContext.Current.CancellationToken);
        Assert.Equal(300_000m, persisted!.PropertyValue);
        var page = await repository.AuditRepository.GetPageAsync(application.Id, 1, 25, TestContext.Current.CancellationToken);
        Assert.Equal(2, page.TotalCount);
    }

    [Fact]
    public async Task FileDocumentStorageSupportsSingleDocumentDeletion()
    {
        var root = CreateTemporaryDirectory();
        try
        {
            var storage = new FileMortgageDocumentStorage(root);
            var applicationId = Guid.NewGuid();
            var firstDocumentId = Guid.NewGuid();
            var secondDocumentId = Guid.NewGuid();

            await storage.SaveAsync(applicationId, firstDocumentId, [1, 2, 3], TestContext.Current.CancellationToken);
            await storage.SaveAsync(applicationId, secondDocumentId, [4, 5, 6], TestContext.Current.CancellationToken);
            await storage.DeleteAsync(applicationId, firstDocumentId, TestContext.Current.CancellationToken);

            Assert.Null(await storage.GetAsync(applicationId, firstDocumentId, TestContext.Current.CancellationToken));
            Assert.Equal([4, 5, 6], await storage.GetAsync(applicationId, secondDocumentId, TestContext.Current.CancellationToken));
        }
        finally
        {
            DeleteTemporaryDirectory(root);
        }
    }

    private static string CreateTemporaryDirectory()
    {
        var path = Path.Combine(Path.GetTempPath(), "pd-mortgages-tests", Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(path);
        return path;
    }

    private static void DeleteTemporaryDirectory(string path)
    {
        if (Directory.Exists(path))
        {
            Directory.Delete(path, true);
        }
    }
}
