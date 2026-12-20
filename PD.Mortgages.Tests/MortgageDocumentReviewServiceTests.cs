using PD.Mortgages.Transport;
using PD.Mortgages.Abstractions.Security;
using PD.Mortgages.Application.Security;
using PD.Mortgages.Abstractions.Services;
using PD.Mortgages.Application.Services;
using PD.Mortgages.Domain.Entities;
using PD.Mortgages.Domain.Types.Enums;
using PD.Mortgages.Infrastructure.Repositories;
using PD.Mortgages.Infrastructure.Storage;

namespace PD.Mortgages.Tests;

public sealed class MortgageDocumentReviewServiceTests
{
    [Fact]
    public async Task StaffReviewIsSavedAndAuditedWithoutRecordingValues()
    {
        var repository = new InMemoryMortgageApplicationRepository();
        var application = MortgageApplication.CreateForEmployee("staff-1");
        var documentId = Guid.NewGuid();
        application.AddDocument(documentId, "document.pdf", 100);
        await repository.AddAsync(application, TestContext.Current.CancellationToken);
        var service = CreateService(repository, new TestActor("staff-1", true, true) { DisplayName = "Alex Example" });

        await service.SetReviewAsync(application.Id, documentId, MortgageDocumentType.ProofOfIncome,
            new Dictionary<string, string> { ["GrossPay"] = "3000" }, application.Version, TestContext.Current.CancellationToken);
        var reviews = await service.GetReviewsAsync(application.Id, TestContext.Current.CancellationToken);
        await service.SetVerificationAsync(application.Id, documentId, true, reviews.ApplicationVersion, TestContext.Current.CancellationToken);
        var verified = await service.GetReviewsAsync(application.Id, TestContext.Current.CancellationToken);
        Assert.Equal("staff-1", Assert.Single(verified.Reviews).VerifiedBy);
        Assert.Equal("Alex Example", Assert.Single(verified.Reviews).VerifiedByName);
        var transported = PD.Mortgages.Transport.MortgageContractMapper.ToApplication(
            PD.Mortgages.Transport.MortgageContractMapper.ToContract(verified));
        Assert.Equal("Alex Example", Assert.Single(transported.Reviews).VerifiedByName);
        var audit = await repository.AuditRepository.GetPageAsync(application.Id, 1, 25, TestContext.Current.CancellationToken);
        Assert.Contains(audit.Events, entry => entry.Action == "Document verified");
        Assert.Contains(audit.Events, entry => entry.Action == "Document review updated");
        Assert.DoesNotContain(audit.Events, entry => entry.Action.Contains("3000"));
    }

    [Fact]
    public async Task NonStaffAndStaleUpdatesAreRejected()
    {
        var repository = new InMemoryMortgageApplicationRepository();
        var application = MortgageApplication.CreateForEmployee("staff-1");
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

    [Fact]
    public async Task AnalysisRequiresStaffAndCurrentVersionAndClearsVerification()
    {
        var repository = new InMemoryMortgageApplicationRepository();
        var storage = new InMemoryMortgageDocumentStorage();
        var application = MortgageApplication.CreateForEmployee("staff-1");
        var documentId = Guid.NewGuid();
        application.AddDocument(documentId, "document.png", 100);
        application.SetDocumentReview(documentId, MortgageDocumentType.ProofOfAddress, new Dictionary<string, string>());
        application.SetDocumentVerification(documentId, true, "staff-1");
        await repository.AddAsync(application, TestContext.Current.CancellationToken);
        await storage.SaveAsync(application.Id, documentId, [1, 2, 3], TestContext.Current.CancellationToken);
        var engine = new AnalysisEngine();
        var customer = new MortgageDocumentAnalysisService(repository, repository.AuditRepository, repository, storage,
            new TestActor("customer", true, false), engine);
        await Assert.ThrowsAsync<UnauthorizedAccessException>(() =>
            customer.AnalyzeAsync(application.Id, documentId, application.Version, TestContext.Current.CancellationToken));
        var staff = new MortgageDocumentAnalysisService(repository, repository.AuditRepository, repository, storage,
            new TestActor("staff-1", true, true), engine);
        await Assert.ThrowsAsync<MortgageConcurrencyException>(() =>
            staff.AnalyzeAsync(application.Id, documentId, application.Version - 1, TestContext.Current.CancellationToken));
        Assert.Equal(0, engine.Calls);
        await staff.AnalyzeAsync(application.Id, documentId, application.Version, TestContext.Current.CancellationToken);
        var reviews = await CreateService(repository, new TestActor("staff-1", true, true))
            .GetReviewsAsync(application.Id, TestContext.Current.CancellationToken);
        var review = Assert.Single(reviews.Reviews);
        Assert.Equal(MortgageDocumentType.ProofOfIncome, review.Type);
        Assert.Equal("3000", review.Values["GrossPay"]);
        Assert.Null(review.VerifiedAtUtc);
        Assert.Equal("demo-v1", review.Analysis!.ClassifierId);
        var audit = await repository.AuditRepository.GetPageAsync(application.Id, 1, 25, TestContext.Current.CancellationToken);
        Assert.Contains(audit.Events, entry => entry.Action == "Document analysed");
        Assert.DoesNotContain(audit.Events, entry => entry.Action.Contains("3000"));
    }

    private sealed class AnalysisEngine : IDocumentAnalysisEngine
    {
        public int Calls { get; private set; }
        public Task<DocumentAnalysisResult> AnalyzeAsync(string fileName, byte[] contents, CancellationToken cancellationToken = default)
        {
            Calls++;
            return Task.FromResult(new DocumentAnalysisResult(MortgageDocumentType.ProofOfIncome,
                new Dictionary<string, string> { ["GrossPay"] = "3000" }, "demo-v1", 0.9));
        }
    }

    private static MortgageDocumentReviewService CreateService(InMemoryMortgageApplicationRepository repository, IApplicationActor actor) =>
        new(repository, repository.AuditRepository, repository, actor);

    private sealed record TestActor(string? SubjectId, bool IsAuthenticated, bool IsStaff) : IApplicationActor
    {
        public string? DisplayName { get; init; }
    }
}
