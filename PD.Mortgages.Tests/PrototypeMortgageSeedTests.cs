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
    private const string TenantId = "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa";
    private const string CustomerId = "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb";
    private static readonly string CustomerAccount = $"account:{TenantId}:{CustomerId}";

    [Fact]
    public async Task SeedCreatesUsableDocumentsAndDoesNotOverwriteExistingApplications()
    {
        var repository = new InMemoryMortgageApplicationRepository();
        var storage = new InMemoryMortgageDocumentStorage();
        var token = TestContext.Current.CancellationToken;
        await PrototypeMortgageSeed.SeedAsync(repository, storage, new HashSet<Guid>(), token);
        var results = await repository.SearchAsync(null, null, 1, 100, token);

        Assert.Equal(17, results.TotalCount);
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
        Assert.Equal(17, (await repository.SearchAsync(null, null, 1, 100, token)).TotalCount);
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
        Assert.Equal(17, (await repository.SearchAsync(null, null, 1, 100, token)).TotalCount);
    }

    [Fact]
    public async Task ConflictingPartialDocumentIsNotOverwritten()
    {
        var repository = new InMemoryMortgageApplicationRepository();
        var storage = new InMemoryMortgageDocumentStorage();
        var token = TestContext.Current.CancellationToken;
        var applicationId = Guid.Parse("30e5a152-d2a3-4f3c-9001-000000000008");
        var documentId = Guid.Parse("30e5a152-d2a3-4f3c-8100-000000000008");
        await storage.SaveAsync(applicationId, documentId, [1, 2, 3], token);
        await Assert.ThrowsAsync<InvalidOperationException>(() =>
            PrototypeMortgageSeed.SeedAsync(repository, storage, new HashSet<Guid>(), token));
        Assert.Equal(new byte[] { 1, 2, 3 }, await storage.GetAsync(applicationId, documentId, token));
        Assert.Null(await repository.GetByIdAsync(applicationId, token));
    }

    [Fact]
    public async Task ConfiguredCustomerSeedsCoverJourneyAndStayPrivate()
    {
        var repository = new InMemoryMortgageApplicationRepository();
        var storage = new InMemoryMortgageDocumentStorage();
        var token = TestContext.Current.CancellationToken;
        var owner = PrototypeMortgageSeed.CustomerAccountId(TenantId, CustomerId);
        Assert.Equal(CustomerAccount, owner);
        await PrototypeMortgageSeed.SeedAsync(repository, storage, new HashSet<Guid>(), owner, token);

        var all = await repository.SearchAsync(null, null, 1, 100, token);
        var customer = await repository.FindByOwnerAsync(CustomerAccount, token);
        var staff = await repository.SearchStaffVisibleAsync(null, null, 1, 100, token);
        Assert.Equal(33, all.TotalCount);
        Assert.Equal(16, customer.Count);
        Assert.Equal(9, customer.Count(application => application.Status == ApplicationStatus.Submitted));
        Assert.DoesNotContain(staff.Applications, application =>
            application.OwnerId == CustomerAccount && application.Status == ApplicationStatus.InProgress);
        Assert.Equal(26, staff.TotalCount);
        Assert.Empty(await repository.FindByOwnerAsync($"account:{TenantId}:cccccccc-cccc-cccc-cccc-cccccccccccc", token));
        Assert.Contains(customer, application => application.PropertyValue is null);
        Assert.Contains(customer, application => application.PropertyValue is not null && application.FirstName is null);
        Assert.Contains(customer, application => application.FirstName is not null && application.AnnualIncome is null);
        Assert.Contains(customer, application => application.AnnualIncome is not null && !application.ConsentsRecorded);
        Assert.Contains(customer, application => application.ConsentsRecorded && application.DecisionInPrinciple is null);
        Assert.Contains(customer, application => application.DecisionInPrinciple is not null && application.SelectedProductId is null);
        Assert.Contains(customer, application => application.Status == ApplicationStatus.InProgress && application.SelectedProductId is not null);
        Assert.Contains(customer, application => application.Status == ApplicationStatus.Submitted && application.Documents.Count == 0);
        Assert.Contains(customer, application => application.Documents.Any(document => document.Review is null));
        Assert.Contains(customer, application => application.Documents.Any(document => document.Review is { VerifiedBy: null }));
        Assert.Contains(customer, application => application.Documents.Any(document => document.Review?.VerifiedBy == "fictional-prototype-seed"));

        await Assert.ThrowsAsync<InvalidOperationException>(() => PrototypeMortgageSeed.SeedAsync(repository, storage,
            all.Applications.Select(application => application.Id).ToHashSet(),
            $"account:{TenantId}:cccccccc-cccc-cccc-cccc-cccccccccccc", token));
        Assert.Equal(16, (await repository.FindByOwnerAsync(CustomerAccount, token)).Count);
    }

    [Fact]
    public async Task CorrectionExamplesAreAddedWithoutReplacingEarlierExamples()
    {
        var repository = new InMemoryMortgageApplicationRepository();
        var storage = new InMemoryMortgageDocumentStorage();
        var token = TestContext.Current.CancellationToken;
        await PrototypeMortgageSeed.SeedAsync(repository, storage, new HashSet<Guid>(), CustomerAccount, token);
        for (var index = 24; index <= 33; index++)
            await repository.DeleteAsync(Guid.Parse($"30e5a152-d2a3-4f3c-9001-{index:x12}"), token);

        var earlier = await repository.SearchAsync(null, null, 1, 100, token);
        Assert.Equal(23, earlier.TotalCount);
        var draft = earlier.Applications.First(application => application.Status == ApplicationStatus.InProgress);
        draft.UpdateApplicant("Edited", "Example", "edited@example.invalid", "+44 7700 900123");
        await repository.UpdateAsync(draft, token);
        await PrototypeMortgageSeed.SeedAsync(repository, storage,
            earlier.Applications.Select(application => application.Id).ToHashSet(), CustomerAccount, token);

        Assert.Equal("Edited", (await repository.GetByIdAsync(draft.Id, token))?.FirstName);
        Assert.Equal(33, (await repository.SearchAsync(null, null, 1, 100, token)).TotalCount);
    }

    [Theory]
    [InlineData(false)]
    [InlineData(true)]
    public async Task CorrectionExamplesCoverTheReviewLifecycleAndSurviveSnapshots(bool customer)
    {
        var repository = new InMemoryMortgageApplicationRepository();
        var token = TestContext.Current.CancellationToken;
        await PrototypeMortgageSeed.SeedAsync(repository, new InMemoryMortgageDocumentStorage(),
            new HashSet<Guid>(), CustomerAccount, token);
        var all = await repository.SearchAsync(null, null, 1, 100, token);
        var examples = all.Applications.Where(application =>
            (application.OwnerId == CustomerAccount) == customer && application.Corrections.Count > 0)
            .Select(application => MortgageApplicationSnapshot.FromDomain(application).ToDomain())
            .ToList();

        Assert.Equal(5, examples.Count);
        Assert.All(examples, application =>
        {
            Assert.Equal(ApplicationStatus.Submitted, application.Status);
            Assert.NotNull(application.DecisionInPrinciple);
            Assert.NotNull(application.SelectedProduct);
            Assert.Equal("Fictional staff", Assert.Single(application.Corrections).StaffName);
        });
        Assert.Contains(examples, application => !application.Corrections.Single().FinancialDetailsChanged &&
            !application.FinancialReviewRequired && application.FinancialReview is null);
        Assert.Contains(examples, application => application.FinancialReviewRequired && application.FinancialReview is null);
        Assert.Contains(examples, application => application.FinancialReviewRequired &&
            application.FinancialReview is { ConfirmedAtUtc: null });
        Assert.Contains(examples, application => !application.FinancialReviewRequired &&
            application.FinancialReview is { ConfirmedAtUtc: not null } && !application.FinancialReviewFollowUpRequired);
        Assert.Contains(examples, application => application.FinancialReviewFollowUpRequired);
    }

    [Fact]
    public void DemoCustomerConfigurationRequiresValidIdentifiers()
    {
        Assert.Null(PrototypeMortgageSeed.CustomerAccountId(null, null));
        Assert.Null(PrototypeMortgageSeed.CustomerAccountId(TenantId, null));
        Assert.Throws<InvalidOperationException>(() => PrototypeMortgageSeed.CustomerAccountId(null, CustomerId));
        Assert.Throws<InvalidOperationException>(() => PrototypeMortgageSeed.CustomerAccountId(TenantId, "invalid"));
        Assert.Throws<InvalidOperationException>(() => PrototypeMortgageSeed.CustomerAccountId(TenantId, " "));
        Assert.Throws<InvalidOperationException>(() => PrototypeMortgageSeed.CustomerAccountId(TenantId, Guid.Empty.ToString()));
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
            var oldId = Guid.Parse("30e5a152-d2a3-4f3c-9000-000000000001");
            database.Applications.Add(new MortgageApplicationRecord
            {
                Id = oldId, IdSearchText = oldId.ToString(), Status = ApplicationStatus.Submitted,
                Version = 1, CreatedByEmployeeId = "fictional-prototype-seed",
                FirstName = "Previous", SnapshotJson = "{}",
                UpdatedAtUtc = DateTime.UtcNow, LastActivityAtUtc = DateTime.UtcNow
            });
            database.AuditEntries.Add(new MortgageApplicationAuditRecord
            {
                ApplicationId = oldId, ActorId = "test-staff", Action = "Previous edit", RecordedAtUtc = DateTime.UtcNow
            });
            await database.SaveChangesAsync(TestContext.Current.CancellationToken);
            database.ChangeTracker.Clear();
            await using var services = new ServiceCollection()
                .AddDbContext<MortgageDbContext>(builder => builder.UseSqlServer(connection))
                .AddScoped<IMortgageApplicationRepository, SqlMortgageApplicationRepository>()
                .AddScoped<IMortgageApplicationAuditRepository, SqlMortgageApplicationAuditRepository>()
                .AddSingleton(TimeProvider.System)
                .AddSingleton<IMortgageDocumentStorage, InMemoryMortgageDocumentStorage>()
                .BuildServiceProvider();
            await Task.WhenAll(PrototypeMortgageSeed.SeedSqlAsync(services, TestContext.Current.CancellationToken),
                PrototypeMortgageSeed.SeedSqlAsync(services, TestContext.Current.CancellationToken));
            Assert.Equal(17, await database.Applications.CountAsync(item => item.DeletedAtUtc == null, TestContext.Current.CancellationToken));
            Assert.Equal(0, await database.Outbox.CountAsync(TestContext.Current.CancellationToken));
            var retired = await database.Applications.AsNoTracking().SingleAsync(item => item.Id == oldId, TestContext.Current.CancellationToken);
            Assert.NotNull(retired.DeletedAtUtc);
            Assert.Null(retired.FirstName);
            Assert.Equal("{}", retired.SnapshotJson);
            Assert.Equal(2, await database.AuditEntries.CountAsync(item => item.ApplicationId == oldId, TestContext.Current.CancellationToken));

            var repository = new SqlMortgageApplicationRepository(database, new SqlMortgageApplicationAuditRepository(database), TimeProvider.System);
            var draftId = Guid.Parse("30e5a152-d2a3-4f3c-9001-000000000002");
            var draft = await repository.GetByIdAsync(draftId, TestContext.Current.CancellationToken);
            Assert.NotNull(draft);
            Assert.True(await repository.TryDeleteDraftAsync(draftId, draft.Version,
                new MortgageApplicationAuditEntry(DateTime.UtcNow, "test-staff", "Draft deleted"),
                null, TestContext.Current.CancellationToken));
            await PrototypeMortgageSeed.SeedSqlAsync(services, TestContext.Current.CancellationToken);
            Assert.Null(await repository.GetByIdAsync(draftId, TestContext.Current.CancellationToken));
            Assert.Equal(18, await database.Applications.CountAsync(TestContext.Current.CancellationToken));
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
