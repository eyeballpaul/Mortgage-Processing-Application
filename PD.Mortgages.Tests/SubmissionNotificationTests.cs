extern alias MortgageApi;
extern alias NotificationWorker;
extern alias OutboxPublisher;

using System.Runtime.CompilerServices;
using System.Net;
using System.Text.Json;
using System.Text.Json.Nodes;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Migrations;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging.Abstractions;
using Microsoft.Extensions.FileProviders;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Options;
using Azure.Messaging.ServiceBus;
using PD.Mortgages.Abstractions.Security;
using PD.Mortgages.Application.Security;
using PD.Mortgages.Abstractions.Services;
using PD.Mortgages.Application.Services;
using PD.Mortgages.Domain.Entities;
using PD.Mortgages.Domain.Types;
using PD.Mortgages.Domain.Types.Enums;
using PD.Mortgages.Infrastructure.Persistence;
using PD.Mortgages.Infrastructure.Repositories;
using PD.Mortgages.Infrastructure.Products;
using PD.Mortgages.Infrastructure.Storage;
using PD.Mortgages.DatabaseBootstrap;
using SubmissionMessage = PD.Mortgages.Events.SubmissionMessage;
using SubmissionOutboxPublisher = OutboxPublisher::PD.Mortgages.OutboxPublisher.SubmissionOutboxPublisher;
using OutboxWakeupService = OutboxPublisher::PD.Mortgages.OutboxPublisher.OutboxWakeupService;
using NotificationServiceBus = PD.Mortgages.Events.NotificationServiceBus;
using NotificationsDbContext = PD.Notifications.Persistence.NotificationsDbContext;
using WorkerMessage = PD.Mortgages.Events.SubmissionMessage;
using WorkerStore = NotificationWorker::PD.Notifications.Worker.SimulatedNotificationStore;
using Worker = NotificationWorker::PD.Notifications.Worker.SubmissionNotificationWorker;
using EmailStore = NotificationWorker::PD.Notifications.Worker.EmailDeliveryStore;
using ReservationStatus = NotificationWorker::PD.Notifications.Worker.ReservationStatus;
using ResendOptions = NotificationWorker::PD.Notifications.Worker.ResendOptions;
using ResendEmailSender = NotificationWorker::PD.Notifications.Worker.ResendEmailSender;
using SendStatus = NotificationWorker::PD.Notifications.Worker.SendStatus;
using EmailDeliveryPendingException = NotificationWorker::PD.Notifications.Worker.EmailDeliveryPendingException;

namespace PD.Mortgages.Tests;

public sealed class SqlServerFactAttribute : FactAttribute, Xunit.v3.ITraitAttribute
{
    public SqlServerFactAttribute(
        [CallerFilePath] string? sourceFilePath = null,
        [CallerLineNumber] int sourceLineNumber = -1)
        : base(sourceFilePath, sourceLineNumber)
    {
        if (string.IsNullOrWhiteSpace(Environment.GetEnvironmentVariable("MORTGAGE_TEST_SQL_CONNECTION")))
            Skip = "Set MORTGAGE_TEST_SQL_CONNECTION to a disposable SQL Server to run SQL integration tests.";
    }

    public IReadOnlyCollection<KeyValuePair<string, string>> GetTraits() => [new("Category", "SqlServer")];
}

public sealed class ServiceBusEmulatorFactAttribute : FactAttribute, Xunit.v3.ITraitAttribute
{
    public ServiceBusEmulatorFactAttribute(
        [CallerFilePath] string? sourceFilePath = null,
        [CallerLineNumber] int sourceLineNumber = -1)
        : base(sourceFilePath, sourceLineNumber)
    {
        if (string.IsNullOrWhiteSpace(Environment.GetEnvironmentVariable("MORTGAGE_TEST_SQL_CONNECTION")) ||
            string.IsNullOrWhiteSpace(Environment.GetEnvironmentVariable("MORTGAGE_TEST_SERVICEBUS_CONNECTION")))
            Skip = "Set disposable SQL and local Service Bus emulator connections to run this integration test.";
    }

    public IReadOnlyCollection<KeyValuePair<string, string>> GetTraits() => [new("Category", "ServiceBusEmulator")];
}

public sealed class SubmissionNotificationTests
{
    [Fact]
    public async Task ResendSendsOnlyConfiguredDemoRecipientWithStableIdempotencyKey()
    {
        var requests = new List<(string? Key, string? Authorization, string Body)>();
        var handler = new FakeResendHandler(async request =>
        {
            requests.Add((request.Headers.GetValues("Idempotency-Key").Single(),
                request.Headers.Authorization?.ToString(), await request.Content!.ReadAsStringAsync()));
            return new HttpResponseMessage(HttpStatusCode.OK)
            {
                Content = new StringContent("{\"id\":\"provider-id\"}", System.Text.Encoding.UTF8, "application/json")
            };
        });
        var options = new ResendOptions("test-key", "sender@example.com", "demo@example.com", 10);
        var sender = new ResendEmailSender(new HttpClient(handler), options);
        var message = new WorkerMessage(Guid.NewGuid(), Guid.NewGuid(), WorkerMessage.Type, 1, DateTime.UtcNow);
        Assert.Equal(SendStatus.Accepted, (await sender.SendAsync(message, CancellationToken.None)).Status);
        Assert.Equal(SendStatus.Accepted, (await sender.SendAsync(message, CancellationToken.None)).Status);
        Assert.Equal(requests[0], requests[1]);
        Assert.Equal($"submission/{message.EventId:D}", requests[0].Key);
        Assert.Equal("Bearer test-key", requests[0].Authorization);
        Assert.Contains("demo@example.com", requests[0].Body);
        Assert.DoesNotContain(message.ApplicationId.ToString(), requests[0].Body);
    }

    [Fact]
    public async Task ResendDistinguishesQuotaAndPermanentFailures()
    {
        var handler = new FakeResendHandler(_ => Task.FromResult(new HttpResponseMessage(HttpStatusCode.TooManyRequests)
        {
            Content = new StringContent("{\"name\":\"daily_quota_exceeded\"}", System.Text.Encoding.UTF8, "application/json")
        }));
        var sender = new ResendEmailSender(new HttpClient(handler),
            new ResendOptions("test-key", "sender@example.com", "demo@example.com", 10));
        var message = new WorkerMessage(Guid.NewGuid(), Guid.NewGuid(), WorkerMessage.Type, 1, DateTime.UtcNow);
        Assert.Equal(SendStatus.QuotaExceeded, (await sender.SendAsync(message, CancellationToken.None)).Status);
        handler.Response = _ => Task.FromResult(new HttpResponseMessage(HttpStatusCode.Unauthorized));
        Assert.Equal(SendStatus.Rejected, (await sender.SendAsync(message, CancellationToken.None)).Status);
    }

    [Fact]
    public void ResendConfigurationRequiresOneRecipientAndSafeLimit()
    {
        var values = new Dictionary<string, string?>
        {
            ["Notifications:Resend:ApiKey"] = "test-key",
            ["Notifications:Resend:From"] = "sender@example.com",
            ["Notifications:Resend:Recipient"] = "demo@example.com",
            ["Notifications:Resend:DailyLimit"] = "10"
        };
        static IConfiguration Build(Dictionary<string, string?> settings) =>
            new ConfigurationBuilder().AddInMemoryCollection(settings).Build();
        Assert.Equal(10, ResendOptions.FromConfiguration(Build(values)).DailyLimit);
        values["Notifications:Resend:Recipient"] = "one@example.com,two@example.com";
        Assert.Throws<InvalidOperationException>(() => ResendOptions.FromConfiguration(Build(values)));
        values["Notifications:Resend:Recipient"] = "demo@example.com";
        values["Notifications:Resend:DailyLimit"] = "101";
        Assert.Throws<InvalidOperationException>(() => ResendOptions.FromConfiguration(Build(values)));
        values["Notifications:Resend:DailyLimit"] = "10";
        values["Notifications:Resend:ApiKey"] = "";
        Assert.Throws<InvalidOperationException>(() => ResendOptions.FromConfiguration(Build(values)));
    }

    [SqlServerFact]
    public async Task EmailReservationsProtectAgainstConcurrentDuplicatesAndRespectQuotaAndExpiry()
    {
        var builder = new SqlConnectionStringBuilder(Environment.GetEnvironmentVariable("MORTGAGE_TEST_SQL_CONNECTION"))
        {
            InitialCatalog = $"notifications_email_test_{Guid.NewGuid():N}"
        };
        var options = new DbContextOptionsBuilder<NotificationsDbContext>().UseSqlServer(builder.ConnectionString).Options;
        await using var first = new NotificationsDbContext(options);
        try
        {
            await first.Database.MigrateAsync();
            await using var second = new NotificationsDbContext(options);
            var message = new WorkerMessage(Guid.NewGuid(), Guid.NewGuid(), WorkerMessage.Type, 1, DateTime.UtcNow);
            var now = DateTime.UtcNow;
            var reservations = await Task.WhenAll(
                new EmailStore(first).ReserveAsync(message, "hash", 2, now, CancellationToken.None),
                new EmailStore(second).ReserveAsync(message, "hash", 2, now, CancellationToken.None));
            Assert.Single(reservations, reservation => reservation.Status == ReservationStatus.Ready);
            Assert.Single(reservations, reservation => reservation.Status == ReservationStatus.Busy);
            await Assert.ThrowsAsync<EmailDeliveryPendingException>(() =>
                new WorkerStore(second).RecordAsync(message, CancellationToken.None));
            var lease = reservations.Single(item => item.Status == ReservationStatus.Ready).LeaseId;
            await new EmailStore(first).FinishAsync(message.EventId, lease, null, CancellationToken.None);
            Assert.Equal(ReservationStatus.Review, (await new EmailStore(first).ReserveAsync(
                message, "changed", 2, now, CancellationToken.None)).Status);
            Assert.Equal(ReservationStatus.Review, (await new EmailStore(first).ReserveAsync(
                message, "hash", 2, now.AddHours(23), CancellationToken.None)).Status);
            var retry = await new EmailStore(first).ReserveAsync(message, "hash", 2, now, CancellationToken.None);
            Assert.Equal(ReservationStatus.Ready, retry.Status);
            await new EmailStore(first).FinishAsync(message.EventId, retry.LeaseId, "provider-id", CancellationToken.None);
            Assert.Equal(ReservationStatus.Accepted, (await new EmailStore(first).ReserveAsync(
                message, "hash", 2, now, CancellationToken.None)).Status);
            Assert.False(await new WorkerStore(first).RecordAsync(message, CancellationToken.None));
            var other = message with { EventId = Guid.NewGuid() };
            Assert.Equal(ReservationStatus.QuotaExceeded, (await new EmailStore(first).ReserveAsync(
                other, "hash", 2, now, CancellationToken.None)).Status);
            Assert.Equal(ReservationStatus.Ready, (await new EmailStore(first).ReserveAsync(
                other, "hash", 2, now.Date.AddDays(1), CancellationToken.None)).Status);
            var simulated = message with { EventId = Guid.NewGuid() };
            Assert.True(await new WorkerStore(first).RecordAsync(simulated, CancellationToken.None));
            Assert.Equal(ReservationStatus.Simulated, (await new EmailStore(first).ReserveAsync(
                simulated, "hash", 2, now, CancellationToken.None)).Status);
        }
        finally
        {
            await first.Database.EnsureDeletedAsync();
        }
    }

    [SqlServerFact]
    public async Task WorkerRecordsResendAcceptanceAndDoesNotSendDuplicateQueueMessages()
    {
        var builder = new SqlConnectionStringBuilder(Environment.GetEnvironmentVariable("MORTGAGE_TEST_SQL_CONNECTION"))
        {
            InitialCatalog = $"notifications_send_test_{Guid.NewGuid():N}"
        };
        var options = new DbContextOptionsBuilder<NotificationsDbContext>().UseSqlServer(builder.ConnectionString).Options;
        await using var db = new NotificationsDbContext(options);
        try
        {
            await db.Database.MigrateAsync();
            var sends = 0;
            var handler = new FakeResendHandler(_ =>
            {
                sends++;
                return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK)
                {
                    Content = new StringContent("{\"id\":\"provider-id\"}", System.Text.Encoding.UTF8, "application/json")
                });
            });
            var resendOptions = new ResendOptions("test-key", "sender@example.com", "demo@example.com", 10);
            await using var services = new ServiceCollection()
                .AddDbContext<NotificationsDbContext>(dbOptions => dbOptions.UseSqlServer(builder.ConnectionString))
                .AddScoped<EmailStore>()
                .AddSingleton(resendOptions)
                .AddSingleton(new ResendEmailSender(new HttpClient(handler), resendOptions))
                .BuildServiceProvider();
            var configuration = new ConfigurationBuilder().AddInMemoryCollection(
                new Dictionary<string, string?> { ["Notifications:Mode"] = "resend" }).Build();
            var worker = new Worker(services.GetRequiredService<IServiceScopeFactory>(), null!, configuration, NullLogger<Worker>.Instance);
            var message = new WorkerMessage(Guid.NewGuid(), Guid.NewGuid(), WorkerMessage.Type, 1, DateTime.UtcNow);
            var first = new TestMessageArgs(BinaryData.FromString(message.Serialize()), message.EventId.ToString("D"));
            var duplicate = new TestMessageArgs(BinaryData.FromString(message.Serialize()), message.EventId.ToString("D"));
            await worker.ProcessMessageAsync(first);
            await worker.ProcessMessageAsync(duplicate);
            Assert.True(first.Completed);
            Assert.True(duplicate.Completed);
            Assert.Equal(1, sends);
            Assert.Equal("provider-id", (await db.EmailDeliveries.SingleAsync()).ProviderMessageId);
            var retryKeys = new List<string>();
            handler.Response = request =>
            {
                sends++;
                retryKeys.Add(request.Headers.GetValues("Idempotency-Key").Single());
                if (retryKeys.Count == 1)
                {
                    var response = new HttpResponseMessage(HttpStatusCode.TooManyRequests)
                    {
                        Content = new StringContent("{\"name\":\"rate_limit_exceeded\"}", System.Text.Encoding.UTF8, "application/json")
                    };
                    response.Headers.RetryAfter = new System.Net.Http.Headers.RetryConditionHeaderValue(TimeSpan.Zero);
                    return Task.FromResult(response);
                }
                return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK)
                {
                    Content = new StringContent("{\"id\":\"retry-id\"}", System.Text.Encoding.UTF8, "application/json")
                });
            };
            var retryMessage = message with { EventId = Guid.NewGuid() };
            var retry = new TestMessageArgs(BinaryData.FromString(retryMessage.Serialize()), retryMessage.EventId.ToString("D"));
            await worker.ProcessMessageAsync(retry);
            Assert.True(retry.Completed);
            Assert.Equal(2, retryKeys.Count);
            Assert.Equal(retryKeys[0], retryKeys[1]);
            handler.Response = _ =>
            {
                sends++;
                return Task.FromResult(new HttpResponseMessage(HttpStatusCode.TooManyRequests)
                {
                    Content = new StringContent("{\"name\":\"daily_quota_exceeded\"}", System.Text.Encoding.UTF8, "application/json")
                });
            };
            var quotaMessage = message with { EventId = Guid.NewGuid() };
            var quota = new TestMessageArgs(BinaryData.FromString(quotaMessage.Serialize()), quotaMessage.EventId.ToString("D"));
            await worker.ProcessMessageAsync(quota);
            Assert.False(quota.Completed);
            Assert.Equal("ResendQuotaExceeded", quota.DeadLetterReason);
            Assert.Equal(4, sends);
        }
        finally
        {
            await db.Database.EnsureDeletedAsync();
        }
    }

    [Fact]
    public async Task ScheduledRecoveryDrainsMultipleBatchesAndSurfacesFailure()
    {
        var counts = new Queue<int>([50, 3, 0]);
        var published = await SubmissionOutboxPublisher.DrainAsync(
            _ => Task.FromResult(counts.Dequeue()), TestContext.Current.CancellationToken);
        Assert.Equal(53, published);
        Assert.Empty(counts);

        await Assert.ThrowsAsync<IOException>(() => SubmissionOutboxPublisher.DrainAsync(
            _ => throw new IOException("unavailable"), TestContext.Current.CancellationToken));
    }

    [Fact]
    public async Task WakeupDrainsEveryBatchBeforeCompletingMessage()
    {
        var args = new TestMessageArgs(BinaryData.FromString("publish-outbox"), Guid.NewGuid().ToString("D"));
        var counts = new Queue<int>([50, 1, 0]);
        await OutboxWakeupService.ProcessWakeupAsync(args, _ =>
        {
            Assert.False(args.Completed);
            return Task.FromResult(counts.Dequeue());
        });
        Assert.True(args.Completed);
        Assert.Empty(counts);
    }

    [Fact]
    public async Task WakeupIsNotCompletedWhenPublishingFails()
    {
        var args = new TestMessageArgs(BinaryData.FromString("publish-outbox"), Guid.NewGuid().ToString("D"));
        await Assert.ThrowsAsync<IOException>(() =>
            OutboxWakeupService.ProcessWakeupAsync(args, _ => throw new IOException("unavailable")));
        Assert.False(args.Completed);
    }

    [Fact]
    public async Task LocalEmulatorRequiresDevelopmentAndLoopback()
    {
        const string localConnection = "Endpoint=sb://localhost:5672;SharedAccessKeyName=RootManageSharedAccessKey;SharedAccessKey=a2V5;UseDevelopmentEmulator=true;";
        static IConfiguration Settings(string connection) => new ConfigurationBuilder().AddInMemoryCollection(
            new Dictionary<string, string?>
            {
                ["Notifications:UseLocalEmulator"] = "true",
                ["Notifications:QueueName"] = "test-submission-notifications",
                ["ConnectionStrings:notification-bus"] = connection
            }).Build();

        await using var client = NotificationServiceBus.Create(Settings(localConnection), new TestEnvironment("Development"));
        Assert.Equal("localhost", client.FullyQualifiedNamespace);
        Assert.Throws<InvalidOperationException>(() => NotificationServiceBus.Create(Settings(localConnection), new TestEnvironment("Production")));
        Assert.Throws<InvalidOperationException>(() => NotificationServiceBus.Create(
            Settings(localConnection.Replace("localhost", "example.com")), new TestEnvironment("Development")));
        Assert.Throws<InvalidOperationException>(() => NotificationServiceBus.Create(
            Settings(localConnection.Replace("UseDevelopmentEmulator=true;", "")), new TestEnvironment("Development")));
    }

    [Fact]
    public async Task AzureNotificationsUseTheConfiguredNamespace()
    {
        var config = new ConfigurationBuilder().AddInMemoryCollection(new Dictionary<string, string?>
        {
            ["Notifications:ServiceBusNamespace"] = "example.servicebus.windows.net",
            ["Notifications:QueueName"] = "submission-notifications"
        }).Build();
        await using var client = NotificationServiceBus.Create(config, new TestEnvironment("Production"));
        Assert.Equal("example.servicebus.windows.net", client.FullyQualifiedNamespace);
    }

    [Fact]
    public void EventEnvelopeAcceptsOnlyMatchingSupportedMessages()
    {
        var message = new SubmissionMessage(Guid.NewGuid(), Guid.NewGuid(), SubmissionMessage.Type, 1, DateTime.UtcNow);
        var body = BinaryData.FromString(message.Serialize());
        Assert.True(SubmissionMessage.TryRead(body, message.EventId.ToString("D"), out var parsed));
        Assert.Equal(message, parsed);
        Assert.False(SubmissionMessage.TryRead(body, Guid.NewGuid().ToString("D"), out _));
        Assert.False(SubmissionMessage.TryRead(BinaryData.FromString("{"), message.EventId.ToString("D"), out _));
        Assert.False(SubmissionMessage.TryRead(BinaryData.FromString((message with { Version = 2 }).Serialize()), message.EventId.ToString("D"), out _));
        Assert.False(SubmissionMessage.TryRead(BinaryData.FromString(
            (message with { OccurredAtUtc = DateTime.SpecifyKind(message.OccurredAtUtc, DateTimeKind.Unspecified) }).Serialize()),
            message.EventId.ToString("D"), out _));
    }

    [Fact]
    public async Task WorkerDeadLettersInvalidMessagesWithoutCompletingThem()
    {
        await using var services = new ServiceCollection().BuildServiceProvider();
        var worker = new Worker(services.GetRequiredService<IServiceScopeFactory>(),
            null!, new ConfigurationBuilder().Build(), NullLogger<Worker>.Instance);
        var args = new TestMessageArgs(BinaryData.FromString("{"), Guid.NewGuid().ToString("D"));

        await worker.ProcessMessageAsync(args);

        Assert.Equal("InvalidSubmissionEvent", args.DeadLetterReason);
        Assert.False(args.Completed);
    }

    [Fact]
    public async Task WorkerDoesNotCompleteWhenProcessingFails()
    {
        await using var services = new ServiceCollection().BuildServiceProvider();
        var worker = new Worker(services.GetRequiredService<IServiceScopeFactory>(),
            null!, new ConfigurationBuilder().Build(), NullLogger<Worker>.Instance);
        var message = new WorkerMessage(Guid.NewGuid(), Guid.NewGuid(), WorkerMessage.Type, 1, DateTime.UtcNow);
        var args = new TestMessageArgs(BinaryData.FromString(message.Serialize()), message.EventId.ToString("D"));

        await Assert.ThrowsAsync<InvalidOperationException>(() => worker.ProcessMessageAsync(args));
        Assert.False(args.Completed);
        Assert.Null(args.DeadLetterReason);
    }

    [SqlServerFact]
    public async Task CustomerAccountListingIsIsolatedAndStaffSearchHidesCustomerDrafts()
    {
        await using var database = await TestDatabase.CreateAsync();
        await using var db = database.Open();
        var repository = new SqlMortgageApplicationRepository(db, new SqlMortgageApplicationAuditRepository(db), TimeProvider.System);
        var customer = new MortgageApplication();
        customer.AssignOwner("account:one");
        var other = new MortgageApplication();
        other.AssignOwner("account:other");
        var staff = MortgageApplication.CreateForEmployee("staff");
        await repository.AddAsync(customer);
        await repository.AddAsync(other);
        await repository.AddAsync(staff);

        Assert.Equal(customer.Id, Assert.Single(await repository.FindByOwnerAsync("account:one")).Id);
        Assert.Empty(await repository.FindByOwnerAsync("ACCOUNT:ONE"));
        var visible = await repository.SearchStaffVisibleAsync(null, null, 1, 25);
        Assert.Contains(visible.Applications, application => application.Id == staff.Id);
        Assert.DoesNotContain(visible.Applications, application => application.Id == customer.Id || application.Id == other.Id);
    }

    [SqlServerFact]
    public async Task CustomerAndStaffSubmissionPathsCreateOneOutboxEventEach()
    {
        await using var database = await TestDatabase.CreateAsync();
        await using var db = database.Open();
        var repository = new SqlMortgageApplicationRepository(db, new SqlMortgageApplicationAuditRepository(db), TimeProvider.System);
        foreach (var isStaff in new[] { false, true })
        {
            var application = CompleteDraft(isStaff);
            await repository.AddAsync(application);
            var service = new MortgageApplicationService(repository, new SqlMortgageApplicationAuditRepository(db),
                new MockProductCatalogClient(new LocalProductCatalogFallback()), new TestEligibilityClient(),
                new InMemoryMortgageDocumentStorage(), new TestActor(isStaff), Options.Create(new MortgageWorkflowOptions()),
                new DocumentUploadValidator(), repository, TimeProvider.System, NullLogger<MortgageApplicationService>.Instance);

            if (isStaff)
                await service.SubmitAsync(application.Id, application.Version);
            else
            {
                var key = Guid.NewGuid();
                await service.SubmitCustomerAsync(application.Id, application.Version, key);
                await service.SubmitCustomerAsync(application.Id, application.Version, key);
            }
            Assert.Equal(1, await db.Outbox.CountAsync(entry => entry.ApplicationId == application.Id));
            Assert.Equal(1, await db.AuditEntries.CountAsync(entry => entry.ApplicationId == application.Id && entry.Action == "Application submitted"));
        }
    }

    [SqlServerFact]
    public async Task SubmissionAuditAndOutboxCommitTogetherAndRejectStaleSubmissions()
    {
        await using var database = await TestDatabase.CreateAsync();
        await using var db = database.Open();
        var repository = new SqlMortgageApplicationRepository(db, new SqlMortgageApplicationAuditRepository(db), TimeProvider.System);
        var application = CompleteDraft();
        await repository.AddAsync(application);
        var stale = await repository.GetByIdAsync(application.Id);
        application.Submit();
        application.RecordAudit("customer", "Application submitted");

        await repository.UpdateAsync(application);

        await using var verify = database.Open();
        Assert.Equal(ApplicationStatus.Submitted, (await verify.Applications.SingleAsync()).Status);
        var outbox = await verify.Outbox.SingleAsync();
        Assert.Equal(application.Id, outbox.ApplicationId);
        Assert.Equal(SubmissionMessage.Type, outbox.EventType);
        Assert.True(SubmissionMessage.TryRead(BinaryData.FromString(outbox.Payload), outbox.Id.ToString("D"), out var message));
        Assert.Equal(application.Id, message!.ApplicationId);
        Assert.Equal("Application submitted", (await verify.AuditEntries.SingleAsync()).Action);
        Assert.Empty(application.PendingEvents);
        Assert.Empty(application.PendingAuditEntries);

        Assert.NotNull(stale);
        stale.Submit();
        stale.RecordAudit("customer", "Application submitted");
        await Assert.ThrowsAsync<MortgageConcurrencyException>(() =>
            new SqlMortgageApplicationRepository(verify, new SqlMortgageApplicationAuditRepository(verify), TimeProvider.System).UpdateAsync(stale));
        Assert.Equal(1, await verify.Outbox.CountAsync());
    }

    [SqlServerFact]
    public async Task SubmissionFailureRollsBackApplicationAuditAndOutbox()
    {
        await using var database = await TestDatabase.CreateAsync();
        await using var db = database.Open();
        var repository = new SqlMortgageApplicationRepository(db, new SqlMortgageApplicationAuditRepository(db), TimeProvider.System);
        var application = CompleteDraft();
        await repository.AddAsync(application);
        application.Submit();
        application.RecordAudit(new string('x', 257), "Application submitted");

        await Assert.ThrowsAsync<DbUpdateException>(() => repository.UpdateAsync(application));

        await using var verify = database.Open();
        Assert.Equal(ApplicationStatus.InProgress, (await verify.Applications.SingleAsync()).Status);
        Assert.Empty(await verify.Outbox.ToListAsync());
        Assert.Empty(await verify.AuditEntries.ToListAsync());
        Assert.Single(application.PendingEvents);
    }

    [SqlServerFact]
    public async Task SeparateNotificationDatabaseDeduplicatesAndRejectsConflictingEvents()
    {
        var builder = new SqlConnectionStringBuilder(Environment.GetEnvironmentVariable("MORTGAGE_TEST_SQL_CONNECTION"))
        {
            InitialCatalog = $"notifications_worker_test_{Guid.NewGuid():N}"
        };
        var options = new DbContextOptionsBuilder<NotificationsDbContext>().UseSqlServer(builder.ConnectionString).Options;
        await using var first = new NotificationsDbContext(options);
        try
        {
            await first.Database.MigrateAsync();
            await using var second = new NotificationsDbContext(options);
            var message = new WorkerMessage(Guid.NewGuid(), Guid.NewGuid(), WorkerMessage.Type, 1, DateTime.UtcNow);
            var results = await Task.WhenAll(
                new WorkerStore(first).RecordAsync(message, CancellationToken.None),
                new WorkerStore(second).RecordAsync(message, CancellationToken.None));

            Assert.Single(results, recorded => recorded);
            await using var verify = new NotificationsDbContext(options);
            Assert.Equal(message.ApplicationId, (await verify.SimulatedNotifications.SingleAsync()).ApplicationId);
            await Assert.ThrowsAsync<InvalidDataException>(() =>
                new WorkerStore(verify).RecordAsync(message with { ApplicationId = Guid.NewGuid() }, CancellationToken.None));

            await using var services = new ServiceCollection()
                .AddDbContext<NotificationsDbContext>(db => db.UseSqlServer(builder.ConnectionString))
                .AddScoped<WorkerStore>()
                .BuildServiceProvider();
            var worker = new Worker(services.GetRequiredService<IServiceScopeFactory>(),
                null!, new ConfigurationBuilder().Build(), NullLogger<Worker>.Instance);
            var duplicate = new TestMessageArgs(BinaryData.FromString(message.Serialize()), message.EventId.ToString("D"));
            await worker.ProcessMessageAsync(duplicate);
            Assert.True(duplicate.Completed);
            Assert.Null(duplicate.DeadLetterReason);
            var conflicting = message with { ApplicationId = Guid.NewGuid() };
            var conflictArgs = new TestMessageArgs(BinaryData.FromString(conflicting.Serialize()), message.EventId.ToString("D"));
            await worker.ProcessMessageAsync(conflictArgs);
            Assert.Equal("ConflictingSubmissionEvent", conflictArgs.DeadLetterReason);
            Assert.False(conflictArgs.Completed);
        }
        finally
        {
            await first.Database.EnsureDeletedAsync();
        }
    }

    [SqlServerFact]
    public async Task HistoricalNotificationsAreCopiedIdempotentlyAndConflictsStopBootstrap()
    {
        await using var source = await TestDatabase.CreateAsync();
        var targetBuilder = new SqlConnectionStringBuilder(source.ConnectionString)
        {
            InitialCatalog = $"notifications_history_test_{Guid.NewGuid():N}"
        };
        var targetOptions = new DbContextOptionsBuilder<NotificationsDbContext>()
            .UseSqlServer(targetBuilder.ConnectionString).Options;
        await using var target = new NotificationsDbContext(targetOptions);
        try
        {
            await target.Database.MigrateAsync();
            var eventId = Guid.NewGuid();
            var applicationId = Guid.NewGuid();
            var recordedAt = DateTime.UtcNow;
            await using (var old = source.Open())
            {
                old.SimulatedNotifications.Add(new SimulatedNotificationRecord
                {
                    EventId = eventId,
                    ApplicationId = applicationId,
                    RecordedAtUtc = recordedAt
                });
                await old.SaveChangesAsync();
            }

            async Task CopyAsync()
            {
                await using var from = new SqlConnection(source.ConnectionString);
                await using var to = new SqlConnection(targetBuilder.ConnectionString);
                await HistoricalNotificationCopy.CopyAsync(from, to);
            }

            await CopyAsync();
            await CopyAsync();
            var copied = await target.SimulatedNotifications.SingleAsync();
            Assert.Equal(eventId, copied.EventId);
            Assert.Equal(applicationId, copied.ApplicationId);
            Assert.Equal(recordedAt, copied.RecordedAtUtc);

            copied.ApplicationId = Guid.NewGuid();
            await target.SaveChangesAsync();
            await Assert.ThrowsAsync<SqlException>(CopyAsync);
        }
        finally
        {
            await target.Database.EnsureDeletedAsync();
        }
    }
    [SqlServerFact]
    public async Task StaffDisplayNameMigrationPreservesExistingAuditEntries()
    {
        var connection = new SqlConnectionStringBuilder(Environment.GetEnvironmentVariable("MORTGAGE_TEST_SQL_CONNECTION"))
        {
            InitialCatalog = $"mortgage_audit_migration_test_{Guid.NewGuid():N}"
        }.ConnectionString;
        var options = new DbContextOptionsBuilder<MortgageDbContext>().UseSqlServer(connection).Options;
        await using var db = new MortgageDbContext(options);
        const string customerAccount = "account:aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa:bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb";
        var seedRepository = new InMemoryMortgageApplicationRepository();
        await PrototypeMortgageSeed.SeedAsync(seedRepository, new InMemoryMortgageDocumentStorage(),
            new HashSet<Guid>(), customerAccount);
        var examples = await seedRepository.SearchAsync(null, null, 1, 100);
        var corrected = examples.Applications.Single(application => application.OwnerId == customerAccount &&
            application.FinancialReview is { ConfirmedAtUtc: not null } && !application.FinancialReviewFollowUpRequired);
        var legacy = examples.Applications.First(application => application.CreatedByEmployeeId is not null &&
            application.Status == ApplicationStatus.Submitted && application.Corrections.Count == 0 &&
            application.Documents.Count > 0);
        var jsonOptions = new JsonSerializerOptions(JsonSerializerDefaults.Web);
        var legacySnapshot = Assert.IsType<JsonObject>(
            JsonSerializer.SerializeToNode(MortgageApplicationSnapshot.FromDomain(legacy), jsonOptions));
        legacySnapshot.Remove("createdByEmployeeName");
        legacySnapshot.Remove("corrections");
        legacySnapshot.Remove("financialReviewRequired");
        legacySnapshot.Remove("financialReview");
        legacySnapshot.Remove("previousFinancialReviews");
        var correctedJson = JsonSerializer.Serialize(MortgageApplicationSnapshot.FromDomain(corrected), jsonOptions);
        var eventId = Guid.NewGuid();
        var now = DateTime.UtcNow;
        try
        {
            await db.GetService<IMigrator>().MigrateAsync("20261127023617_SubmissionNotifications");
            foreach (var application in new[] { legacy, corrected })
            {
                var json = application.Id == legacy.Id ? legacySnapshot.ToJsonString(jsonOptions) : correctedJson;
                await db.Database.ExecuteSqlAsync($"""
                    INSERT INTO MortgageApplications
                        (Id, Version, IdSearchText, Status, UpdatedAtUtc, LastActivityAtUtc,
                         CreatedByEmployeeId, FirstName, LastName, Email, SnapshotJson)
                    VALUES ({application.Id}, {application.Version}, {application.Id.ToString()}, {"Submitted"},
                        {application.UpdatedAtUtc}, {now}, {application.CreatedByEmployeeId}, {application.FirstName},
                        {application.LastName}, {application.Email}, {json})
                    """);
            }
            await db.Database.ExecuteSqlAsync($"""
                INSERT INTO MortgageApplicationAuditEntries (ApplicationId, RecordedAtUtc, ActorId, Action)
                VALUES ({corrected.Id}, {now}, {"staff-id"}, {"Application submitted"})
                """);
            await db.Database.ExecuteSqlAsync($"""
                INSERT INTO SubmissionOutbox (Id, ApplicationId, OccurredAtUtc)
                VALUES ({eventId}, {corrected.Id}, {now})
                """);
            await db.Database.MigrateAsync();
            var repository = new SqlMortgageApplicationRepository(db, new SqlMortgageApplicationAuditRepository(db), TimeProvider.System);
            var restoredLegacy = await repository.GetByIdAsync(legacy.Id);
            Assert.NotNull(restoredLegacy);
            Assert.Empty(restoredLegacy.Corrections);
            AssertDocumentsPreserved(legacy, restoredLegacy);
            var restored = await repository.GetByIdAsync(corrected.Id);
            Assert.NotNull(restored);
            Assert.Equal(customerAccount, restored.OwnerId);
            Assert.Equal(corrected.DecisionInPrinciple, restored.DecisionInPrinciple);
            Assert.Equal(corrected.SelectedProduct, restored.SelectedProduct);
            Assert.Equal(corrected.FinancialReview, restored.FinancialReview);
            Assert.Equal(corrected.Corrections.Single(), restored.Corrections.Single());
            AssertDocumentsPreserved(corrected, restored);
            Assert.Single(await repository.FindByOwnerAsync(customerAccount));
            var outbox = await db.Outbox.SingleAsync();
            Assert.Equal(eventId, outbox.Id);
            Assert.Equal(corrected.Id, outbox.ApplicationId);
            Assert.Equal(SubmissionMessage.Type, outbox.EventType);
            Assert.True(SubmissionMessage.TryRead(BinaryData.FromString(outbox.Payload), eventId.ToString("D"), out var backfilled));
            Assert.Equal(corrected.Id, backfilled!.ApplicationId);

            var entry = await db.AuditEntries.SingleAsync();
            Assert.Equal("staff-id", entry.ActorId);
            Assert.Equal("Application submitted", entry.Action);
            Assert.Null(entry.ActorDisplayName);
            entry.ActorDisplayName = "Staff name";
            await db.SaveChangesAsync();
            db.ChangeTracker.Clear();
            Assert.Equal("Staff name", (await db.AuditEntries.SingleAsync()).ActorDisplayName);

            var changed = restored.Corrections.Single().After with { PhoneNumber = "+44 7700 900998" };
            restored.CorrectSubmittedDetails(changed, "Fictional contact update", "staff-id", "Staff name");
            await repository.UpdateAsync(restored);
            var resaved = await repository.GetByIdAsync(corrected.Id);
            Assert.NotNull(resaved);
            Assert.Equal(2, resaved.Corrections.Count);
            Assert.Equal(corrected.FinancialReview, resaved.FinancialReview);
            AssertDocumentsPreserved(corrected, resaved);
            Assert.Equal(eventId, (await db.Outbox.SingleAsync()).Id);
        }
        finally
        {
            await db.Database.EnsureDeletedAsync();
        }

        static void AssertDocumentsPreserved(MortgageApplication expected, MortgageApplication actual)
        {
            Assert.Equal(expected.Documents.Count, actual.Documents.Count);
            foreach (var document in expected.Documents)
            {
                var restored = Assert.Single(actual.Documents, item => item.Id == document.Id);
                Assert.Equal(document.FileName, restored.FileName);
                Assert.Equal(document.SizeInBytes, restored.SizeInBytes);
                Assert.Equal(document.Review?.Type, restored.Review?.Type);
                Assert.Equal(document.Review?.VerifiedBy, restored.Review?.VerifiedBy);
                if (document.Review is not null)
                {
                    Assert.NotNull(restored.Review);
                    Assert.Equal(document.Review.Values.OrderBy(pair => pair.Key),
                        restored.Review.Values.OrderBy(pair => pair.Key));
                }
            }
        }
    }

    [SqlServerFact]
    public async Task ScheduledRecoveryDrainsEligibleRowsWithoutWakeupAndRespectsActiveLeases()
    {
        await using var database = await TestDatabase.CreateAsync();
        await using var seed = database.Open();
        var now = DateTime.UtcNow;
        var pending = Enumerable.Range(0, 102)
            .Select(index => OutboxRow(Guid.NewGuid(), Guid.NewGuid(), now.AddSeconds(-200 + index)))
            .ToList();
        var active = OutboxRow(Guid.NewGuid(), Guid.NewGuid(), now);
        active.LeaseId = Guid.NewGuid();
        active.LeaseUntilUtc = now.AddMinutes(5);
        pending[0].LeaseId = Guid.NewGuid();
        pending[0].LeaseUntilUtc = now.AddMinutes(-1);
        seed.Outbox.AddRange(pending);
        seed.Outbox.Add(active);
        await seed.SaveChangesAsync();

        await using var services = new ServiceCollection()
            .AddDbContext<MortgageDbContext>(options => options.UseSqlServer(database.ConnectionString))
            .BuildServiceProvider();
        var publisher = new SubmissionOutboxPublisher(services.GetRequiredService<IServiceScopeFactory>(),
            TimeProvider.System, NullLogger<SubmissionOutboxPublisher>.Instance);
        var sender = new TestSender();
        Assert.Equal(102, await SubmissionOutboxPublisher.DrainAsync(
            token => publisher.PublishBatchAsync(sender, token), TestContext.Current.CancellationToken));
        Assert.Equal(102, sender.Count);
        await using var check = database.Open();
        Assert.Null((await check.Outbox.AsNoTracking().SingleAsync(item => item.Id == active.Id)).PublishedAtUtc);
        await check.Outbox.Where(item => item.Id == active.Id)
            .ExecuteUpdateAsync(update => update.SetProperty(item => item.LeaseUntilUtc, DateTime.UtcNow.AddSeconds(-1)));
        Assert.Equal(1, await SubmissionOutboxPublisher.DrainAsync(
            token => publisher.PublishBatchAsync(sender, token), TestContext.Current.CancellationToken));
        Assert.Equal(103, sender.Count);
    }

    [SqlServerFact]
    public async Task PublisherClaimsOnceAndRetriesAfterAnExpiredLease()
    {
        await using var database = await TestDatabase.CreateAsync();
        await using var seed = database.Open();
        var eventId = Guid.NewGuid();
        seed.Outbox.Add(OutboxRow(eventId, Guid.NewGuid(), DateTime.UtcNow));
        await seed.SaveChangesAsync();
        await using var services = new ServiceCollection()
            .AddDbContext<MortgageDbContext>(options => options.UseSqlServer(database.ConnectionString))
            .BuildServiceProvider();
        var publisher = new SubmissionOutboxPublisher(services.GetRequiredService<IServiceScopeFactory>(),
            TimeProvider.System, NullLogger<SubmissionOutboxPublisher>.Instance);
        var failed = new TestSender { Fail = true };
        await Assert.ThrowsAsync<IOException>(() => publisher.PublishBatchAsync(failed, CancellationToken.None));

        await using var check = database.Open();
        var pending = await check.Outbox.AsNoTracking().SingleAsync();
        Assert.Null(pending.PublishedAtUtc);
        Assert.NotNull(pending.LeaseId);
        await check.Outbox.ExecuteUpdateAsync(update =>
            update.SetProperty(entry => entry.LeaseUntilUtc, DateTime.UtcNow.AddSeconds(-1)));
        var sender = new TestSender();
        await Task.WhenAll(publisher.PublishBatchAsync(sender, CancellationToken.None),
            publisher.PublishBatchAsync(sender, CancellationToken.None));

        Assert.Equal(1, sender.Count);
        Assert.Equal(eventId.ToString("D"), sender.LastMessageId);
        Assert.True(SubmissionMessage.TryRead(sender.LastBody!, sender.LastMessageId!, out _));
        Assert.NotNull((await check.Outbox.AsNoTracking().SingleAsync()).PublishedAtUtc);
    }

    [ServiceBusEmulatorFact]
    public async Task PublisherAndWorkerProcessAnEventThroughTheLocalEmulator()
    {
        await using var database = await TestDatabase.CreateAsync();
        var targetBuilder = new SqlConnectionStringBuilder(database.ConnectionString)
        {
            InitialCatalog = $"notifications_emulator_test_{Guid.NewGuid():N}"
        };
        var targetOptions = new DbContextOptionsBuilder<NotificationsDbContext>()
            .UseSqlServer(targetBuilder.ConnectionString).Options;
        await using var target = new NotificationsDbContext(targetOptions);
        try
        {
            await target.Database.MigrateAsync();
            var eventId = Guid.NewGuid();
            var applicationId = Guid.NewGuid();
            await using (var seed = database.Open())
            {
                seed.Outbox.Add(OutboxRow(eventId, applicationId, DateTime.UtcNow));
                await seed.SaveChangesAsync();
            }

            var config = new ConfigurationBuilder().AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["Notifications:UseLocalEmulator"] = "true",
                ["Notifications:QueueName"] = "test-submission-notifications",
                ["ConnectionStrings:notification-bus"] = Environment.GetEnvironmentVariable("MORTGAGE_TEST_SERVICEBUS_CONNECTION")
            }).Build();
            await using var client = NotificationServiceBus.Create(config, new TestEnvironment("Development"));
            await using var services = new ServiceCollection()
                .AddDbContext<MortgageDbContext>(options => options.UseSqlServer(database.ConnectionString))
                .AddDbContext<NotificationsDbContext>(options => options.UseSqlServer(targetBuilder.ConnectionString))
                .AddScoped<WorkerStore>()
                .BuildServiceProvider();
            var worker = new Worker(services.GetRequiredService<IServiceScopeFactory>(), client, config, NullLogger<Worker>.Instance);
            await worker.StartAsync(CancellationToken.None);
            try
            {
                var publisher = new SubmissionOutboxPublisher(services.GetRequiredService<IServiceScopeFactory>(),
                    TimeProvider.System, NullLogger<SubmissionOutboxPublisher>.Instance);
                await using var sender = client.CreateSender("test-submission-notifications");
                await publisher.PublishBatchAsync(sender, CancellationToken.None);

                using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(90));
                while (!await target.SimulatedNotifications.AsNoTracking().AnyAsync(row =>
                    row.EventId == eventId && row.ApplicationId == applicationId, timeout.Token))
                    await Task.Delay(500, timeout.Token);

                await using var check = database.Open();
                Assert.NotNull((await check.Outbox.AsNoTracking().SingleAsync()).PublishedAtUtc);
            }
            finally
            {
                await worker.StopAsync(CancellationToken.None);
                worker.Dispose();
            }
        }
        finally
        {
            await target.Database.EnsureDeletedAsync();
        }
    }

    private static MortgageApplication CompleteDraft(bool isStaff = false)
    {
        var application = isStaff ? MortgageApplication.CreateForEmployee("staff") : new MortgageApplication();
        if (!isStaff) application.AssignOwner("customer");
        application.UpdateApplicant("Jane", "Doe", "jane@example.com", "07123456789");
        application.UpdateQualification(300_000, 30_000);
        application.UpdateFinances(100_000, 1_000, EmploymentType.Employed);
        application.RecordConsents(false, "terms", "customer");
        TestEligibilityClient.Record(application);
        application.SelectProduct("fixed-2", new SelectedMortgageProductSnapshot("fixed-2", "Fixed", 4, 999, 5, 2, 90, "1"));
        return application;
    }

    private static MortgageOutboxRecord OutboxRow(Guid eventId, Guid applicationId, DateTime occurredAtUtc) => new()
    {
        Id = eventId,
        ApplicationId = applicationId,
        EventType = SubmissionMessage.Type,
        Payload = new SubmissionMessage(eventId, applicationId, SubmissionMessage.Type, 1,
            DateTime.SpecifyKind(occurredAtUtc, DateTimeKind.Utc)).Serialize(),
        OccurredAtUtc = occurredAtUtc
    };

    private sealed class TestSender : ServiceBusSender
    {
        private int count;
        public bool Fail { get; init; }
        public int Count => count;
        public string? LastMessageId { get; private set; }
        public BinaryData? LastBody { get; private set; }

        public override Task SendMessageAsync(ServiceBusMessage message, CancellationToken cancellationToken = default)
        {
            if (Fail) throw new IOException("Simulated send failure.");
            Interlocked.Increment(ref count);
            LastMessageId = message.MessageId;
            LastBody = message.Body;
            return Task.CompletedTask;
        }
    }

    private sealed class TestMessageArgs(BinaryData body, string messageId)
            : ProcessMessageEventArgs(ServiceBusModelFactory.ServiceBusReceivedMessage(body: body, messageId: messageId),
                new TestReceiver(), CancellationToken.None)
    {
        public bool Completed { get; private set; }
        public string? DeadLetterReason { get; private set; }

        public override Task CompleteMessageAsync(ServiceBusReceivedMessage message, CancellationToken cancellationToken = default)
        {
            Completed = true;
            return Task.CompletedTask;
        }

        public override Task DeadLetterMessageAsync(ServiceBusReceivedMessage message, string deadLetterReason,
            string? deadLetterErrorDescription = null, CancellationToken cancellationToken = default)
        {
            DeadLetterReason = deadLetterReason;
            return Task.CompletedTask;
        }
    }

    private sealed class FakeResendHandler(Func<HttpRequestMessage, Task<HttpResponseMessage>> response) : HttpMessageHandler
    {
        public Func<HttpRequestMessage, Task<HttpResponseMessage>> Response { get; set; } = response;
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken) =>
            Response(request);
    }

    private sealed class TestReceiver : ServiceBusReceiver;

    private sealed class TestEnvironment(string environmentName) : IHostEnvironment
    {
        public string EnvironmentName { get; set; } = environmentName;
        public string ApplicationName { get; set; } = "Tests";
        public string ContentRootPath { get; set; } = ".";
        public IFileProvider ContentRootFileProvider { get; set; } = new NullFileProvider();
    }

    private sealed class TestActor(bool isStaff) : ICustomerAccountActor
    {
        public string SubjectId => isStaff ? "staff" : "customer";
        public string? SessionId => null;
        public string? AccountId => isStaff ? null : "customer";
        public bool IsAuthenticated => true;
        public bool IsStaff => isStaff;
    }

    private sealed class TestDatabase(DbContextOptions<MortgageDbContext> options, string connectionString) : IAsyncDisposable
    {
        public string ConnectionString => connectionString;

        public static async Task<TestDatabase> CreateAsync()
        {
            var builder = new SqlConnectionStringBuilder(Environment.GetEnvironmentVariable("MORTGAGE_TEST_SQL_CONNECTION"))
            {
                InitialCatalog = $"mortgage_notification_test_{Guid.NewGuid():N}"
            };
            var options = new DbContextOptionsBuilder<MortgageDbContext>().UseSqlServer(builder.ConnectionString).Options;
            var database = new TestDatabase(options, builder.ConnectionString);
            await using var context = database.Open();
            await context.Database.MigrateAsync();
            return database;
        }

        public MortgageDbContext Open() => new(options);

        public async ValueTask DisposeAsync()
        {
            await using var context = Open();
            await context.Database.EnsureDeletedAsync();
        }
    }
}
