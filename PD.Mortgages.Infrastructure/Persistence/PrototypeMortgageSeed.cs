using System.Globalization;
using System.Text;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using PD.Mortgages.Domain.Entities;
using PD.Mortgages.Domain.Repositories;
using PD.Mortgages.Domain.Types.Enums;

namespace PD.Mortgages.Infrastructure.Persistence;

public static class PrototypeMortgageSeed
{
    private const string Actor = "fictional-prototype-seed";
    private static readonly SeedCase[] Cases =
    [
        new(1, false, 0), new(2, false, 1), new(3, false, 2),
        new(4, false, 3), new(5, false, 4), new(6, false, 5),
        new(7, false, 6), new(8, false, 6, 1),
        new(9, false, 7), new(10, false, 7, 1),
        new(11, false, 7, 2, true), new(12, false, 7, 3, true, true),
        new(13, true, 0), new(14, true, 1), new(15, true, 2),
        new(16, true, 3), new(17, true, 4), new(18, true, 5),
        new(19, true, 6), new(20, true, 7), new(21, true, 7, 1),
        new(22, true, 7, 2, true), new(23, true, 7, 3, true, true),
        new(24, false, 7, Correction: CorrectionCase.Contact),
        new(25, false, 7, 1, Correction: CorrectionCase.Pending),
        new(26, false, 7, 2, true, Correction: CorrectionCase.Assessed),
        new(27, false, 7, 3, true, true, CorrectionCase.FollowUp),
        new(28, false, 7, 3, true, true, CorrectionCase.Confirmed),
        new(29, true, 7, Correction: CorrectionCase.Contact),
        new(30, true, 7, 1, Correction: CorrectionCase.Pending),
        new(31, true, 7, 2, true, Correction: CorrectionCase.Assessed),
        new(32, true, 7, 3, true, true, CorrectionCase.Confirmed),
        new(33, true, 7, 3, true, true, CorrectionCase.FollowUp)
    ];

    private enum CorrectionCase { None, Contact, Pending, Assessed, Confirmed, FollowUp }

    private sealed record SeedCase(int Index, bool Customer, int Step, int Documents = 0,
        bool Reviewed = false, bool Verified = false, CorrectionCase Correction = CorrectionCase.None);

    public static string? CustomerAccountId(string? tenant, string? customer)
    {
        if (string.IsNullOrEmpty(customer))
            return null;
        if (!Guid.TryParse(tenant, out var tenantId) || tenantId == Guid.Empty ||
            !Guid.TryParse(customer, out var customerId) || customerId == Guid.Empty)
            throw new InvalidOperationException("The demo customer tenant and object IDs must be valid non-empty GUIDs.");
        return $"account:{tenantId:D}:{customerId:D}";
    }

    public static async Task SeedSqlAsync(IServiceProvider services, CancellationToken cancellationToken = default)
        => await SeedSqlAsync(services, null, cancellationToken);

    public static async Task SeedSqlAsync(IServiceProvider services, string? customerAccountId,
        CancellationToken cancellationToken = default)
    {
        await using var scope = services.CreateAsyncScope();
        var db = scope.ServiceProvider.GetRequiredService<MortgageDbContext>();
        await db.Database.OpenConnectionAsync(cancellationToken);
        var locked = false;
        try
        {
            await using var command = db.Database.GetDbConnection().CreateCommand();
            command.CommandText = """
                DECLARE @result int;
                EXEC @result = sp_getapplock @Resource = 'PD.Mortgages.PrototypeSeed',
                    @LockMode = 'Exclusive', @LockOwner = 'Session', @LockTimeout = 60000;
                SELECT @result;
                """;
            var result = Convert.ToInt32(await command.ExecuteScalarAsync(cancellationToken));
            if (result < 0)
                throw new InvalidOperationException($"Could not acquire the prototype seed lock (SQL result {result}).");
            locked = true;

            var seedIds = Cases.Select(item => ApplicationId(item.Index)).ToArray();
            var existing = (await db.Applications.AsNoTracking().Where(application => seedIds.Contains(application.Id))
                .Select(application => application.Id)
                .ToListAsync(cancellationToken)).ToHashSet();
            await SeedAsync(scope.ServiceProvider.GetRequiredService<IMortgageApplicationRepository>(),
                scope.ServiceProvider.GetRequiredService<IMortgageDocumentStorage>(), existing, customerAccountId, cancellationToken);
            await RetireLegacySeedsAsync(db, cancellationToken);
        }
        finally
        {
            try
            {
                if (locked)
                {
                    await using var release = db.Database.GetDbConnection().CreateCommand();
                    release.CommandText = """
                        DECLARE @result int;
                        EXEC @result = sp_releaseapplock @Resource = 'PD.Mortgages.PrototypeSeed', @LockOwner = 'Session';
                        SELECT @result;
                        """;
                    var result = Convert.ToInt32(await release.ExecuteScalarAsync(CancellationToken.None));
                    if (result < 0)
                        throw new InvalidOperationException($"Could not release the prototype seed lock (SQL result {result}).");
                }
            }
            finally
            {
                await db.Database.CloseConnectionAsync();
            }
        }
    }

    public static async Task SeedAsync(IMortgageApplicationRepository repository, IMortgageDocumentStorage storage,
        IReadOnlySet<Guid> existingIds, CancellationToken cancellationToken = default)
        => await SeedAsync(repository, storage, existingIds, null, cancellationToken);

    public static async Task SeedAsync(IMortgageApplicationRepository repository, IMortgageDocumentStorage storage,
        IReadOnlySet<Guid> existingIds, string? customerAccountId, CancellationToken cancellationToken = default)
    {
        foreach (var item in Cases)
        {
            if (item.Customer && customerAccountId is null)
                continue;
            var index = item.Index;
            var id = ApplicationId(index);
            if (existingIds.Contains(id))
            {
                if (item.Customer)
                {
                    var existingApplication = await repository.GetByIdAsync(id, cancellationToken);
                    if (existingApplication is not null &&
                        !string.Equals(existingApplication.OwnerId, customerAccountId, StringComparison.Ordinal))
                        throw new InvalidOperationException("Existing customer demo applications belong to a different account.");
                }
                continue;
            }

            var application = BuildApplication(item, customerAccountId);
            for (var documentIndex = 0; documentIndex < item.Documents; documentIndex++)
            {
                var type = documentIndex switch
                {
                    0 => MortgageDocumentType.ProofOfAddress,
                    1 => MortgageDocumentType.ProofOfIncome,
                    _ => MortgageDocumentType.ProofOfIdentity
                };
                var documentId = Guid.Parse($"30e5a152-d2a3-4f3c-810{documentIndex}-{index:x12}");
                var contents = CreateDocument(index, type);
                var existing = await storage.GetAsync(id, documentId, cancellationToken);
                if (existing is null)
                    await storage.SaveAsync(id, documentId, contents, cancellationToken);
                else if (!existing.AsSpan().SequenceEqual(contents))
                    throw new InvalidOperationException($"Existing prototype document {documentId} does not match the seed; no content was overwritten.");

                if (item.Customer)
                    application.AddSubmittedCustomerDocument(documentId, $"{type}-fictional.pdf", contents.Length);
                else
                    application.AddStaffDocument(documentId, $"{type}-fictional.pdf", contents.Length);
                if (item.Reviewed)
                {
                    application.SetDocumentReview(documentId, type, ReviewValues(index, type));
                    if (item.Verified)
                        application.SetDocumentVerification(documentId, true, Actor);
                }
            }

            application.RecordAudit(Actor, "Fictional prototype application seeded; reviews are simulated");
            await repository.AddAsync(application, cancellationToken);
        }
    }

    private static Guid ApplicationId(int index) => Guid.Parse($"30e5a152-d2a3-4f3c-9001-{index:x12}");

    private static MortgageApplication BuildApplication(SeedCase item, string? customerAccountId)
    {
        var index = item.Index;
        var application = item.Customer ? new MortgageApplication() : MortgageApplication.CreateForEmployee(Actor);
        if (item.Customer)
            application.AssignOwner(customerAccountId ?? throw new InvalidOperationException("Customer seed account is required."));
        var income = AnnualIncome(index);
        var property = 180_000m + index * 15_000m;
        var deposit = 40_000m + index * 2_000m;
        var firstName = $"Demo{index:00}";
        var email = $"demo{index:00}@example.invalid";
        var phone = $"+44 7700 900{index:000}";
        var employment = (EmploymentType)((index - 1) % 4);
        if (item.Step >= 1)
            application.UpdateQualification(property, deposit);
        if (item.Step >= 2)
            application.UpdateApplicant(firstName, "Applicant", email, phone);
        if (item.Step >= 3)
            application.UpdateFinances(income, index * 75m, employment);
        if (item.Step >= 4)
            application.RecordConsents(index % 3 != 0, "prototype-demo", application.OwnerId ?? Actor);
        if (item.Step >= 5)
        {
            var maximum = income * 4.5m;
            application.RecordIndicativeDecision(new DecisionInPrincipleResult(
                index % 3 == 0 ? DecisionInPrincipleOutcome.CreditCheckNotSelected :
                property - deposit <= maximum ? DecisionInPrincipleOutcome.WithinIndicativeRange : DecisionInPrincipleOutcome.AboveIndicativeRange,
                property - deposit, index % 3 == 0 ? null : maximum, DateTime.UtcNow, "fictional-demo"));
        }
        if (item.Step >= 6)
            application.SelectProduct("fixed-5", new SelectedMortgageProductSnapshot(
                "fixed-5", "5 year fixed", 4.09m, 999m, 5.5m, 5, 90, "fictional-demo"));
        if (item.Step >= 7)
            application.Submit();

        application = MortgageApplication.Rehydrate(ApplicationId(index), application.Version, application.OwnerId,
            application.CreatedAtUtc, application.UpdatedAtUtc, application.Status, application.FirstName,
            application.LastName, application.Email, application.PhoneNumber, application.PropertyValue,
            application.Deposit, application.AnnualIncome, application.MonthlyCommitments, application.EmploymentType,
            application.CreditCheckConsent, application.ConsentsRecorded, application.DecisionInPrinciple,
            application.SelectedProductId, application.SelectedProduct, application.Documents, application.LegacyAuditTrail,
            application.CreatedByEmployeeId, application.ConsentHistory, application.SubmissionKey, application.SubmissionExpectedVersion);
        if (item.Correction == CorrectionCase.None)
            return application;

        var values = new ApplicationCorrectionValues(
            firstName, "Applicant", email, phone, property, deposit, income, index * 75m, employment);
        var correctedIncome = Math.Max(income + 5_000m, Math.Ceiling((property - deposit) / 4.5m));
        application.CorrectSubmittedDetails(item.Correction == CorrectionCase.Contact
                ? values with { PhoneNumber = "+44 7700 900999" }
                : values with { AnnualIncome = correctedIncome },
            "Fictional correction for demonstration", Actor, "Fictional staff");
        if (item.Correction is CorrectionCase.Contact or CorrectionCase.Pending)
            return application;

        var eligible = item.Correction != CorrectionCase.FollowUp;
        var decision = new DecisionInPrincipleResult(
            application.CreditCheckConsent ? DecisionInPrincipleOutcome.WithinIndicativeRange :
                DecisionInPrincipleOutcome.CreditCheckNotSelected,
            property - deposit, application.CreditCheckConsent ? correctedIncome * 4.5m : null,
            DateTime.UtcNow, "fictional-demo-review");
        application.RecordFinancialCorrectionReview(decision, eligible,
            eligible ? application.SelectedProduct : null, Actor, "Fictional staff");
        if (item.Correction is CorrectionCase.Confirmed or CorrectionCase.FollowUp)
            application.ConfirmFinancialCorrectionReview(Actor, "Fictional staff");
        return application;
    }

    private static async Task RetireLegacySeedsAsync(MortgageDbContext db, CancellationToken cancellationToken)
    {
        var ids = Enumerable.Range(1, 12)
            .Select(index => Guid.Parse($"30e5a152-d2a3-4f3c-9000-{index:x12}")).ToArray();
        await using var transaction = await db.Database.BeginTransactionAsync(cancellationToken);
        var legacy = await db.Applications.AsNoTracking()
            .Where(item => ids.Contains(item.Id) && item.DeletedAtUtc == null)
            .Select(item => new { item.Id, item.Version, item.CreatedByEmployeeId })
            .ToListAsync(cancellationToken);
        if (legacy.Any(item => item.CreatedByEmployeeId != Actor))
            throw new InvalidOperationException("A legacy demo application no longer has the expected seed owner.");
        var now = DateTime.UtcNow;
        foreach (var item in legacy)
        {
            var count = await db.Applications.Where(record => record.Id == item.Id && record.Version == item.Version &&
                    record.DeletedAtUtc == null && record.CreatedByEmployeeId == Actor)
                .ExecuteUpdateAsync(updates => updates
                    .SetProperty(record => record.Version, record => record.Version + 1)
                    .SetProperty(record => record.DeletedAtUtc, now)
                    .SetProperty(record => record.UpdatedAtUtc, now)
                    .SetProperty(record => record.FirstName, (string?)null)
                    .SetProperty(record => record.LastName, (string?)null)
                    .SetProperty(record => record.Email, (string?)null)
                    .SetProperty(record => record.OwnerId, (string?)null)
                    .SetProperty(record => record.CreatedByEmployeeId, (string?)null)
                    .SetProperty(record => record.SnapshotJson, "{}"), cancellationToken);
            if (count != 1)
                throw new InvalidOperationException("A legacy demo application changed during replacement; retry after reviewing it.");
            db.AuditEntries.Add(new MortgageApplicationAuditRecord
            {
                ApplicationId = item.Id, RecordedAtUtc = now,
                ActorId = Actor, Action = "Fictional prototype application replaced"
            });
        }
        await db.SaveChangesAsync(cancellationToken);
        await transaction.CommitAsync(cancellationToken);
    }

    private static decimal AnnualIncome(int index) =>
        index % 4 == 0 ? 24_000m + index * 1_000m : 32_000m + index * 3_000m;

    private static Dictionary<string, string> ReviewValues(int index, MortgageDocumentType type) => type switch
    {
        MortgageDocumentType.ProofOfAddress => new() { ["Address"] = $"{index + 10} Example Lane, Sampleton, ZZ1 1ZZ", ["DocumentDate"] = "2025-12-15" },
        MortgageDocumentType.ProofOfIncome => new() { ["GrossPay"] = (AnnualIncome(index) / 12).ToString("F2", CultureInfo.InvariantCulture), ["PayPeriod"] = "Monthly" },
        MortgageDocumentType.ProofOfIdentity => new() { ["DocumentKind"] = "Fictional identity record", ["ExpiryDate"] = "2030-12-31" },
        _ => throw new ArgumentOutOfRangeException(nameof(type))
    };

    private static byte[] CreateDocument(int index, MortgageDocumentType type)
    {
        var lines = new List<string> { "FICTIONAL DEMONSTRATION ONLY", $"Name: Demo{index:00} Applicant" };
        lines.Add(type switch
        {
            MortgageDocumentType.ProofOfAddress => "Example household statement",
            MortgageDocumentType.ProofOfIncome => "Example earnings statement",
            MortgageDocumentType.ProofOfIdentity => "Example identity record - not an identity document",
            _ => throw new ArgumentOutOfRangeException(nameof(type))
        });
        lines.AddRange(ReviewValues(index, type).Select(pair => $"{pair.Key switch
        {
            "GrossPay" => "Gross pay",
            "PayPeriod" => "Pay period",
            "DocumentDate" => "Statement date",
            "DocumentKind" => "Document kind",
            "ExpiryDate" => "Expiry date",
            _ => pair.Key
        }}: {pair.Value}"));
        var stream = "BT\n/F1 14 Tf\n48 780 Td\n" +
            string.Join("\n0 -26 Td\n", lines.Select(line =>
                $"({line.Replace("\\", "\\\\").Replace("(", "\\(").Replace(")", "\\)")}) Tj")) + "\nET\n";
        var objects = new[]
        {
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 5 0 R >> >> /Contents 4 0 R >>",
            $"<< /Length {Encoding.ASCII.GetByteCount(stream)} >>\nstream\n{stream}endstream",
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"
        };
        using var output = new MemoryStream();
        void Write(string value) => output.Write(Encoding.ASCII.GetBytes(value));
        Write("%PDF-1.4\n");
        var offsets = new List<long>();
        for (var i = 0; i < objects.Length; i++)
        {
            offsets.Add(output.Position);
            Write($"{i + 1} 0 obj\n{objects[i]}\nendobj\n");
        }
        var xref = output.Position;
        Write($"xref\n0 {objects.Length + 1}\n0000000000 65535 f \n");
        foreach (var offset in offsets)
            Write($"{offset:0000000000} 00000 n \n");
        Write($"trailer\n<< /Size {objects.Length + 1} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n");
        return output.ToArray();
    }
}
