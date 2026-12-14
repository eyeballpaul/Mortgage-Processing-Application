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

    public static async Task SeedSqlAsync(IServiceProvider services, CancellationToken cancellationToken = default)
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

            var seedIds = Enumerable.Range(1, 12).Select(ApplicationId).ToArray();
            var existing = (await db.Applications.AsNoTracking().Where(application => seedIds.Contains(application.Id))
                .Select(application => application.Id)
                .ToListAsync(cancellationToken)).ToHashSet();
            await SeedAsync(scope.ServiceProvider.GetRequiredService<IMortgageApplicationRepository>(),
                scope.ServiceProvider.GetRequiredService<IMortgageDocumentStorage>(), existing, cancellationToken);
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
    {
        for (var index = 1; index <= 12; index++)
        {
            var id = ApplicationId(index);
            if (existingIds.Contains(id))
                continue;

            var application = BuildApplication(index);
            var count = (index - 1) % 4;
            for (var documentIndex = 0; documentIndex < count; documentIndex++)
            {
                var type = documentIndex switch
                {
                    0 => MortgageDocumentType.ProofOfAddress,
                    1 => MortgageDocumentType.ProofOfIncome,
                    _ => MortgageDocumentType.ProofOfIdentity
                };
                var documentId = Guid.Parse($"30e5a152-d2a3-4f3c-800{documentIndex}-{index:x12}");
                var contents = CreateDocument(index, type);
                var existing = await storage.GetAsync(id, documentId, cancellationToken);
                if (existing is null)
                    await storage.SaveAsync(id, documentId, contents, cancellationToken);
                else if (!existing.AsSpan().SequenceEqual(contents))
                    throw new InvalidOperationException($"Existing prototype document {documentId} does not match the seed; no content was overwritten.");

                application.AddStaffDocument(documentId, $"{type}-fictional.pdf", contents.Length);
                if (index % 3 != 0)
                {
                    application.SetDocumentReview(documentId, type, ReviewValues(index, type));
                    if (index % 3 == 2)
                        application.SetDocumentVerification(documentId, true, Actor);
                }
            }

            await repository.AddAsync(application,
                new MortgageApplicationAuditEntry(DateTime.UtcNow, Actor, "Fictional prototype application seeded; reviews are simulated"),
                cancellationToken);
        }
    }

    private static Guid ApplicationId(int index) => Guid.Parse($"30e5a152-d2a3-4f3c-9000-{index:x12}");

    private static MortgageApplication BuildApplication(int index)
    {
        var application = MortgageApplication.CreateForEmployee(Actor);
        var income = AnnualIncome(index);
        var property = 180_000m + index * 15_000m;
        var deposit = 40_000m + index * 2_000m;
        application.UpdateApplicant($"Demo{index:00}", "Applicant", $"demo{index:00}@example.invalid", $"+44 7700 900{index:000}");
        application.UpdateQualification(property, deposit);
        application.UpdateFinances(income, index * 75m, (EmploymentType)((index - 1) % 4));
        application.RecordConsents(index % 3 != 0, "prototype-demo", Actor);
        var maximum = income * 4.5m;
        application.RecordIndicativeDecision(new DecisionInPrincipleResult(
            index % 3 == 0 ? DecisionInPrincipleOutcome.CreditCheckNotSelected :
            property - deposit <= maximum ? DecisionInPrincipleOutcome.WithinIndicativeRange : DecisionInPrincipleOutcome.AboveIndicativeRange,
            property - deposit, index % 3 == 0 ? null : maximum, DateTime.UtcNow, "fictional-demo"));
        application.SelectProduct("fixed-5", new SelectedMortgageProductSnapshot(
            "fixed-5", "5 year fixed", 4.09m, 999m, 5.5m, 5, 90, "fictional-demo"));
        if (index > 4)
            application.Submit();

        return MortgageApplication.Rehydrate(ApplicationId(index), application.Version, application.OwnerId,
            application.CreatedAtUtc, application.UpdatedAtUtc, application.Status, application.FirstName,
            application.LastName, application.Email, application.PhoneNumber, application.PropertyValue,
            application.Deposit, application.AnnualIncome, application.MonthlyCommitments, application.EmploymentType,
            application.CreditCheckConsent, application.ConsentsRecorded, application.DecisionInPrinciple,
            application.SelectedProductId, application.SelectedProduct, application.Documents, application.AuditTrail,
            application.CreatedByEmployeeId, application.ConsentHistory, application.SubmissionKey, application.SubmissionExpectedVersion);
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
