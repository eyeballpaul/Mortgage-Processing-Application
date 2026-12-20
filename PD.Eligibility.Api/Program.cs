using System.Security.Cryptography;
using System.Text;
using System.Text.Json.Serialization;
using PD.Eligibility.Api;
using PD.ServiceDefaults;
using PD.ServiceDefaults.Middleware;
using PD.ServiceDefaults.Configuration;
using PD.ServiceDefaults.HealthChecks;
using Microsoft.AspNetCore.Diagnostics.HealthChecks;

var builder = WebApplication.CreateBuilder(args);
builder.ConfigureSerilog("eligibility-api");
builder.Services.AddOptionalTracing(builder.Environment, "eligibility-api");
builder.Services.ConfigureHttpJsonOptions(options =>
    options.SerializerOptions.Converters.Add(new JsonStringEnumConverter()));
builder.Services.Configure<RouteHandlerOptions>(options => options.ThrowOnBadRequest = false);
builder.Services.AddOpenApi();
builder.Services.AddProblemDetails();

// Add security services
builder.Services.AddMortgageApiCors(builder.Configuration);
builder.Services.AddMortgageApiRateLimiting(builder.Configuration);

builder.Services.AddHealthChecks();
builder.Services.AddSingleton<IEligibilityService, EligibilityService>();
var app = builder.Build();
var key = app.Configuration["EligibilityService:ApiKey"];
if (string.IsNullOrWhiteSpace(key) || key.Length < 32)
    throw new InvalidOperationException("EligibilityService:ApiKey must contain at least 32 characters.");

app.UseGlobalExceptionHandler();
app.UseCorrelationId();
// Add security middleware
app.UseSecurityHeaders();
app.UseMortgageApiCors(builder.Configuration);

app.UseStatusCodePages();
app.UseMiddleware<RequestTelemetryMiddleware>();
app.UseRateLimiter();
app.Use(async (context, next) =>
{
    if (context.Request.Path.StartsWithSegments("/api") &&
        (!context.Request.Headers.TryGetValue("X-Eligibility-Service-Key", out var supplied) ||
         !CryptographicOperations.FixedTimeEquals(Encoding.UTF8.GetBytes(supplied.ToString()), Encoding.UTF8.GetBytes(key))))
    {
        context.Response.StatusCode = StatusCodes.Status401Unauthorized;
        return;
    }
    await next();
});
app.MapHealthChecks("/health/live", new HealthCheckOptions { Predicate = _ => false, ResponseWriter = HealthCheckResponseWriter.WriteResponseAsync }).AllowAnonymous().DisableRateLimiting();
app.MapHealthChecks("/health/ready", new HealthCheckOptions { Predicate = check => check.Tags.Contains("ready"), ResponseWriter = HealthCheckResponseWriter.WriteResponseAsync }).AllowAnonymous().DisableRateLimiting();
app.MapHealthChecks("/health/deep", new HealthCheckOptions { Predicate = check => check.Tags.Contains("deep"), ResponseWriter = HealthCheckResponseWriter.WriteResponseAsync }).AllowAnonymous().DisableRateLimiting();
app.MapHealthChecks("/health", new HealthCheckOptions { ResponseWriter = HealthCheckResponseWriter.WriteResponseAsync }).AllowAnonymous().DisableRateLimiting();
app.MapEligibility();
if (app.Environment.IsDevelopment()) app.MapOpenApi();
app.Run();

public partial class Program { }
