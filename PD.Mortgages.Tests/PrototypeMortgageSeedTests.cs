using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using PD.Mortgages.Domain.Entities;
using PD.Mortgages.Domain.Repositories;
using PD.Mortgages.Domain.Types.Enums;
using PD.Mortgages.Infrastructure.Persistence;
using PD.Mortgages.Infrastructure.Repositories;
using PD.Mortgages.Infrastructure.Storage;
using UglyToad.PdfPig;

namespace PD.Mortgages.Tests;

public sealed class PrototypeMortgageSeedTests
{
    [Fact]
    public async Task SeedCreatesUsableDocumentsAndDoesNotOverwriteExistingApplications()
    {
        var repository = new InMemoryMortgageApplicationRepository();
        var storage = new InMemoryMortgageDocumentStorage();
        var token = TestContext.Current.CancellationToken;
        await PrototypeMortgageSeed.SeedAsync(repository, storage, new HashSet<Guid>(), token);
        var results = await repository.SearchAsync(null, null, 1, 100, token);

        Assert.Equal(12, results.TotalCount);
        Assert.Contains(results.Applications, a => a.Status == ApplicationStatus.InProgress);
        Assert.Contains(results.Applications, a => a.Status == ApplicationStatus.Submitted);
        Assert.Contains(results.Applications, a => a.DecisionInPrinciple?.Outcome == DecisionInPrincipleOutcome.AboveIndicativeRange);
        Assert.Contains(results.Applications, a => a.DecisionInPrinciple?.Outcome == DecisionInPrincipleOutcome.WithinIndicativeRange);
        Assert.Contains(results.Applications, a => a.DecisionInPrinciple?.Outcome == DecisionInPrincipleOutcome.CreditCheckNotSelected);
        Assert.Contains(results.Applications, a => a.Documents.Count == 0);
        Assert.Contains(results.Applications, a => a.Documents.Any(d => d.Review is null));
        Assert.Contains(results.Applications, a => a.Documents.Any(d => d.Review?.VerifiedBy == "fictional-prototype-seed"));
        Assert.All(results.Applications.SelectMany(a => a.Documents), document => Assert.Null(document.Review?.Analysis));

        foreach (var application in results.Applications)
        {
            foreach (var document in application.Documents)
            {
                var bytes = await storage.GetAsync(application.Id, document.Id, token);
                Assert.NotNull(bytes);
                using var pdf = PdfDocument.Open(bytes);
                Assert.Equal(1, pdf.NumberOfPages);
                Assert.Contains("FICTIONAL DEMONSTRATION ONLY", pdf.GetPage(1).Text);
                Assert.Contains(application.FirstName!, pdf.GetPage(1).Text);
                var label = document.FileName switch
                {
                    "ProofOfAddress-fictional.pdf" => "Address:",
                    "ProofOfIncome-fictional.pdf" => "Gross pay:",
                    "ProofOfIdentity-fictional.pdf" => "Document kind:",
                    _ => throw new InvalidOperationException("Unexpected fictional document.")
                };
                Assert.Contains(label, pdf.GetPage(1).Text);
            }
        }

        var draft = results.Applications.First(a => a.Status == ApplicationStatus.InProgress);
        draft.UpdateApplicant("Edited", "Example", "edited@example.invalid", "+44 7700 900123");
        await repository.UpdateAsync(draft, token);
        await PrototypeMortgageSeed.SeedAsync(repository, storage, results.Applications.Select(a => a.Id).ToHashSet(), token);
        Assert.Equal("Edited", (await repository.GetByIdAsync(draft.Id, token))!.FirstName);
        Assert.Equal(12, (await repository.SearchAsync(null, null, 1, 100, token)).TotalCount);
    }

    [Fact]
    public async Task RetryRecoversDocumentSavedBeforeFailure()
    {
        var repository = new InMemoryMortgageApplicationRepository();
        var storage = new FailAfterFirstSaveStorage();
        var token = TestContext.Current.CancellationToken;
        await Assert.ThrowsAsync<IOException>(() => PrototypeMortgageSeed.SeedAsync(repository, storage, new HashSet<Guid>(), token));
        var existing = await repository.SearchAsync(null, null, 1, 100, token);
        await PrototypeMortgageSeed.SeedAsync(repository, storage, existing.Applications.Select(a => a.Id).ToHashSet(), token);
        Assert.Equal(12, (await repository.SearchAsync(null, null, 1, 100, token)).TotalCount);
    }

    [Fact]
    public async Task ConflictingPartialDocumentIsNotOverwritten()
    {
        var repository = new InMemoryMortgageApplicationRepository();
        var storage = new InMemoryMortgageDocumentStorage();
        var token = TestContext.Current.CancellationToken;
        var applicationId = Guid.Parse("30e5a152-d2a3-4f3c-9000-000000000002");
        var documentId = Guid.Parse("30e5a152-d2a3-4f3c-8000-000000000002");
        await storage.SaveAsync(applicationId, documentId, [1, 2, 3], token);
        await Assert.ThrowsAsync<InvalidOperationException>(() =>
            PrototypeMortgageSeed.SeedAsync(repository, storage, new HashSet<Guid>(), token));
        Assert.Equal(new byte[] { 1, 2, 3 }, await storage.GetAsync(applicationId, documentId, token));
        Assert.Null(await repository.GetByIdAsync(applicationId, token));
    }

    [SqlServerFact]
    public async Task ConcurrentSqlSeedsDoNotDuplicateApplicationsOrCreateOutboxEntries()
    {
        var connection = new SqlConnectionStringBuilder(Environment.GetEnvironmentVariable("MORTGAGE_TEST_SQL_CONNECTION"))
        {
            InitialCatalog = $"mortgage_seed_test_{Guid.NewGuid():N}"
        }.ConnectionString;
        var options = new DbContextOptionsBuilder<MortgageDbContext>().UseSqlServer(connection).Options;
        await using var database = new MortgageDbContext(options);
        try
        {
            await database.Database.MigrateAsync(TestContext.Current.CancellationToken);
            await using var services = new ServiceCollection()
                .AddDbContext<MortgageDbContext>(builder => builder.UseSqlServer(connection))
                .AddScoped<IMortgageApplicationRepository, SqlMortgageApplicationRepository>()
                .AddSingleton<IMortgageDocumentStorage, InMemoryMortgageDocumentStorage>()
                .BuildServiceProvider();
            await Task.WhenAll(PrototypeMortgageSeed.SeedSqlAsync(services, TestContext.Current.CancellationToken),
                PrototypeMortgageSeed.SeedSqlAsync(services, TestContext.Current.CancellationToken));
            Assert.Equal(12, await database.Applications.CountAsync(TestContext.Current.CancellationToken));
            Assert.Equal(0, await database.SubmissionOutbox.CountAsync(TestContext.Current.CancellationToken));

            var repository = new SqlMortgageApplicationRepository(database);
            var draftId = Guid.Parse("30e5a152-d2a3-4f3c-9000-000000000002");
            var draft = await repository.GetByIdAsync(draftId, TestContext.Current.CancellationToken);
            Assert.NotNull(draft);
            Assert.True(await repository.TryDeleteDraftAsync(draftId, draft.Version,
                new MortgageApplicationAuditEntry(DateTime.UtcNow, "test-staff", "Draft deleted"),
                null, TestContext.Current.CancellationToken));
            await PrototypeMortgageSeed.SeedSqlAsync(services, TestContext.Current.CancellationToken);
            Assert.Null(await repository.GetByIdAsync(draftId, TestContext.Current.CancellationToken));
            Assert.Equal(12, await database.Applications.CountAsync(TestContext.Current.CancellationToken));
        }
        finally
        {
            await database.Database.EnsureDeletedAsync(CancellationToken.None);
        }
    }

    private sealed class FailAfterFirstSaveStorage : IMortgageDocumentStorage
    {
        private readonly InMemoryMortgageDocumentStorage inner = new();
        private bool failed;

        public async Task SaveAsync(Guid applicationId, Guid documentId, byte[] contents, CancellationToken cancellationToken = default)
        {
            await inner.SaveAsync(applicationId, documentId, contents, cancellationToken);
            if (!failed)
            {
                failed = true;
                throw new IOException("Simulated interruption after saving.");
            }
        }

        public Task<byte[]?> GetAsync(Guid applicationId, Guid documentId, CancellationToken cancellationToken = default) =>
            inner.GetAsync(applicationId, documentId, cancellationToken);
        public Task DeleteAsync(Guid applicationId, Guid documentId, CancellationToken cancellationToken = default) =>
            inner.DeleteAsync(applicationId, documentId, cancellationToken);
        public Task DeleteAllAsync(Guid applicationId, CancellationToken cancellationToken = default) =>
            inner.DeleteAllAsync(applicationId, cancellationToken);
    }
}
