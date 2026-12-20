using Microsoft.AspNetCore.Diagnostics.HealthChecks;
using PD.Products.Application.Services;
using PD.Products.Domain.Services;
using PD.Products.Api.Health;
using PD.Products.Api.Middleware;
using PD.ServiceDefaults;
using PD.ServiceDefaults.Middleware;
using PD.ServiceDefaults.Configuration;
using PD.ServiceDefaults.HealthChecks;
using PD.Products.Infrastructure.Persistence;
using System.Threading.RateLimiting;

var builder = WebApplication.CreateBuilder(args);
builder.ConfigureSerilog("products-api");
builder.Services.AddOptionalTracing(builder.Environment, "products-api");

if (!builder.Environment.IsDevelopment() && builder.Environment.EnvironmentName != "Test" &&
    (!string.Equals(builder.Configuration["Persistence:Provider"], "SqlServer", StringComparison.OrdinalIgnoreCase) ||
     string.IsNullOrWhiteSpace(builder.Configuration["ProductService:ApiKey"])))
{
    throw new InvalidOperationException("The Products API requires SQL Server and a product service API key outside Development.");
}

builder.Services.AddControllers();
builder.Services.AddProblemDetails();

// Add security services
builder.Services.AddMortgageApiCors(builder.Configuration);
builder.Services.AddMortgageApiRateLimiting(builder.Configuration);

builder.Services.AddHealthChecks()
    .AddCheck<ProductCatalogHealthCheck>("product-catalog", tags: ["deep"]);
builder.Services.AddProductPersistence(builder.Configuration);
builder.Services.AddSingleton<ProductEligibilityService>();
builder.Services.AddScoped<IProductService, ProductService>();

var app = builder.Build();
await app.Services.MigrateProductDatabaseAsync(builder.Configuration);

app.UseHttpsRedirection();

app.UseGlobalExceptionHandler();
app.UseCorrelationId();
// Add security middleware
app.UseSecurityHeaders();
app.UseMortgageApiCors(builder.Configuration);

app.UseMiddleware<RequestTelemetryMiddleware>();
app.UseMiddleware<ProductApiKeyMiddleware>();
app.UseRateLimiter();
app.MapControllers();
app.MapHealthChecks("/health/live", new HealthCheckOptions
{
    Predicate = _ => false,
    ResponseWriter = HealthCheckResponseWriter.WriteResponseAsync
}).AllowAnonymous().DisableRateLimiting();
app.MapHealthChecks("/health/ready", new HealthCheckOptions
{
    Predicate = check => check.Tags.Contains("ready"),
    ResponseWriter = HealthCheckResponseWriter.WriteResponseAsync
}).AllowAnonymous().DisableRateLimiting();
app.MapHealthChecks("/health/deep", new HealthCheckOptions
{
    Predicate = check => check.Tags.Contains("deep"),
    ResponseWriter = HealthCheckResponseWriter.WriteResponseAsync
}).AllowAnonymous().DisableRateLimiting();
app.MapHealthChecks("/health", new HealthCheckOptions
{
    ResponseWriter = HealthCheckResponseWriter.WriteResponseAsync
}).AllowAnonymous().DisableRateLimiting();

app.Run();

public partial class Program { }
