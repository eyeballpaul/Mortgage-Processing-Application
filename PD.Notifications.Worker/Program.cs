using PD.Notifications.Persistence;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using PD.Notifications.Worker;
using PD.Mortgages.Events;
using PD.ServiceDefaults.Middleware;

var builder = Host.CreateApplicationBuilder(args);
builder.ConfigureSerilogForWorker("notifications-worker");
if (builder.Configuration.GetValue<bool>("Notifications:Enabled"))
{
    var mode = builder.Configuration["Notifications:Mode"] ?? "simulation";
    if (mode is not ("simulation" or "resend"))
        throw new InvalidOperationException("Notifications:Mode must be simulation or resend.");
    var connectionString = builder.Configuration.GetConnectionString("notifications")
        ?? throw new InvalidOperationException("ConnectionStrings:notifications is required.");
    builder.Services.AddDbContext<NotificationsDbContext>(options => options.UseSqlServer(connectionString));
    builder.Services.AddScoped<SimulatedNotificationStore>();
    if (mode == "resend")
    {
        builder.Services.AddSingleton(ResendOptions.FromConfiguration(builder.Configuration));
        builder.Services.AddScoped<EmailDeliveryStore>();
        builder.Services.AddHttpClient<ResendEmailSender>(client =>
        {
            client.Timeout = TimeSpan.FromSeconds(15);
            client.MaxResponseContentBufferSize = 65536;
        }).ConfigurePrimaryHttpMessageHandler(() => new HttpClientHandler { AllowAutoRedirect = false });
    }
    builder.Services.AddSingleton(NotificationServiceBus.Create(builder.Configuration, builder.Environment));
    builder.Services.AddHostedService<SubmissionNotificationWorker>();
}

using var host = builder.Build();
if (builder.Configuration.GetValue<bool>("Notifications:UseLocalEmulator") &&
    builder.Configuration.GetValue<bool>("Notifications:Enabled"))
{
    await using var scope = host.Services.CreateAsyncScope();
    await scope.ServiceProvider.GetRequiredService<NotificationsDbContext>().Database.MigrateAsync();
}
if (!builder.Configuration.GetValue<bool>("Notifications:Enabled"))
    host.Services.GetRequiredService<ILoggerFactory>().CreateLogger("Notifications")
        .LogInformation("Notifications are disabled.");
await host.RunAsync();
