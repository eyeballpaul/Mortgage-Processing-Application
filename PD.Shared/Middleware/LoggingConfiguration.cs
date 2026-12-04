using Serilog;
using Serilog.Core;
using Serilog.Events;

namespace PD.Shared.Middleware;

public static class LoggingConfiguration
{
    public static void ConfigureSerilog(this WebApplicationBuilder builder, string serviceName)
    {
        var isDevelopment = builder.Environment.IsDevelopment();
        var minimumLogLevel = isDevelopment ? LogEventLevel.Debug : LogEventLevel.Information;

        var loggerConfiguration = new LoggerConfiguration()
            .MinimumLevel.Is(minimumLogLevel)
            .Enrich.FromLogContext()
            .Enrich.WithThreadId()
            .Enrich.WithProperty("ServiceName", serviceName)
            .Enrich.WithProperty("Environment", builder.Environment.EnvironmentName);

        if (isDevelopment)
        {
            loggerConfiguration
                .WriteTo.Console(outputTemplate: "[{Timestamp:yyyy-MM-dd HH:mm:ss.fff zzz}] [{Level:u3}] {Message:lj}{NewLine}{Exception}");
        }
        else
        {
            loggerConfiguration
                .WriteTo.Console(outputTemplate: "{Timestamp:yyyy-MM-dd HH:mm:ss} [{Level:u3}] {Message:lj}{NewLine}{Exception}");
        }

        var applicationInsightsConnectionString = builder.Configuration["ApplicationInsights:ConnectionString"];
        if (!string.IsNullOrWhiteSpace(applicationInsightsConnectionString))
        {
            loggerConfiguration
                .WriteTo.ApplicationInsights(
                    applicationInsightsConnectionString,
                    TelemetryConverter.Events);
        }

        Log.Logger = loggerConfiguration.CreateLogger();
        builder.Host.UseSerilog();
    }

    public static void ConfigureSerilogForWorker(this HostApplicationBuilder builder, string serviceName)
    {
        var isDevelopment = builder.Environment.IsDevelopment();
        var minimumLogLevel = isDevelopment ? LogEventLevel.Debug : LogEventLevel.Information;

        var loggerConfiguration = new LoggerConfiguration()
            .MinimumLevel.Is(minimumLogLevel)
            .Enrich.FromLogContext()
            .Enrich.WithThreadId()
            .Enrich.WithProperty("ServiceName", serviceName)
            .Enrich.WithProperty("Environment", builder.Environment.EnvironmentName);

        if (isDevelopment)
        {
            loggerConfiguration
                .WriteTo.Console(outputTemplate: "[{Timestamp:yyyy-MM-dd HH:mm:ss.fff zzz}] [{Level:u3}] {Message:lj}{NewLine}{Exception}");
        }
        else
        {
            loggerConfiguration
                .WriteTo.Console(outputTemplate: "{Timestamp:yyyy-MM-dd HH:mm:ss} [{Level:u3}] {Message:lj}{NewLine}{Exception}");
        }

        var applicationInsightsConnectionString = builder.Configuration["ApplicationInsights:ConnectionString"];
        if (!string.IsNullOrWhiteSpace(applicationInsightsConnectionString))
        {
            loggerConfiguration
                .WriteTo.ApplicationInsights(
                    applicationInsightsConnectionString,
                    TelemetryConverter.Events);
        }

        Log.Logger = loggerConfiguration.CreateLogger();
        builder.Services.AddSerilog();
    }
}
