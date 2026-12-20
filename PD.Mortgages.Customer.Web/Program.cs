using Microsoft.AspNetCore.Diagnostics.HealthChecks;
using Microsoft.EntityFrameworkCore;
using PD.Mortgages.CustomerSessions;
using PD.Mortgages.Client;
using PD.Mortgages.Application.Services;
using PD.ServiceDefaults;
using PD.ServiceDefaults.Configuration;
using PD.Mortgages.Web.Services;
using PD.Mortgages.Web.Security;
using PD.Mortgages.Web.Configuration;
using PD.Mortgages.Web.Health;
using PD.ServiceDefaults.Middleware;
using System.Threading.RateLimiting;
using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.AspNetCore.Authentication.OpenIdConnect;
using Microsoft.Identity.Web;
using Microsoft.IdentityModel.Protocols.OpenIdConnect;

var builder = WebApplication.CreateBuilder(args);
builder.ConfigureSerilog("customer-web");
builder.Services.AddOptionalTracing(builder.Environment, "customer-web");

builder.Services.AddControllersWithViews();
var customerIdentityEnabled = builder.Configuration.GetValue<bool>("CustomerIdentity:Enabled");
if (customerIdentityEnabled &&
    (!Guid.TryParse(builder.Configuration["CustomerIdentity:TenantId"], out var customerTenant) || customerTenant == Guid.Empty ||
     !Guid.TryParse(builder.Configuration["CustomerIdentity:ClientId"], out var customerClient) || customerClient == Guid.Empty ||
     string.IsNullOrWhiteSpace(builder.Configuration["CustomerIdentity:ClientSecret"]) ||
     !Uri.TryCreate(builder.Configuration["CustomerIdentity:Instance"], UriKind.Absolute, out var customerAuthority) ||
     customerAuthority.Scheme != Uri.UriSchemeHttps))
    throw new InvalidOperationException("CustomerIdentity requires a valid HTTPS instance, tenant ID, client ID and client secret.");

if (customerIdentityEnabled)
{
    builder.Services.AddAuthentication(OpenIdConnectDefaults.AuthenticationScheme)
        .AddMicrosoftIdentityWebApp(builder.Configuration.GetSection("CustomerIdentity"));
    builder.Services.Configure<OpenIdConnectOptions>(OpenIdConnectDefaults.AuthenticationScheme, options =>
    {
        options.ResponseType = OpenIdConnectResponseType.Code;
        options.MapInboundClaims = false;
        options.SaveTokens = false;
    });
}
else
{
    builder.Services.AddAuthentication(CookieAuthenticationDefaults.AuthenticationScheme).AddCookie();
}
builder.Services.Configure<Microsoft.AspNetCore.Authentication.AuthenticationOptions>(options =>
{
    options.DefaultAuthenticateScheme = CookieAuthenticationDefaults.AuthenticationScheme;
    options.DefaultSignInScheme = CookieAuthenticationDefaults.AuthenticationScheme;
    options.DefaultChallengeScheme = CookieAuthenticationDefaults.AuthenticationScheme;
});
builder.Services.Configure<CookieAuthenticationOptions>(CookieAuthenticationDefaults.AuthenticationScheme, options =>
{
    options.Cookie.Name = "__Host-PDMortgages.Customer";
    options.Cookie.Path = "/";
    options.Cookie.HttpOnly = true;
    options.Cookie.SecurePolicy = CookieSecurePolicy.Always;
    options.Cookie.SameSite = SameSiteMode.Lax;
    options.LoginPath = "/account/login";
});
builder.Services.AddAuthorization();
builder.Services.AddRateLimiter(options =>
{
    PrototypeRequestRateLimiting.Configure(options);
    options.AddPolicy("application-creation", context =>
        RateLimitPartition.GetFixedWindowLimiter(
            context.Connection.RemoteIpAddress?.ToString() ?? "unknown",
            _ => new FixedWindowRateLimiterOptions
            {
                PermitLimit = 5,
                Window = TimeSpan.FromMinutes(10),
                QueueLimit = 0
            }));
    options.AddPolicy("dependency-check", context =>
        RateLimitPartition.GetFixedWindowLimiter(
            context.Connection.RemoteIpAddress?.ToString() ?? "unknown",
            _ => new FixedWindowRateLimiterOptions
            {
                PermitLimit = 10,
                Window = TimeSpan.FromMinutes(1),
                QueueLimit = 0
            }));
});
builder.Services.AddSingleton<OperatorHealthCheckKey>();
builder.Services.AddProblemDetails();
builder.Services.AddAzureBlobDataProtection(builder.Configuration);
ProductionConfigurationValidator.Validate(builder.Environment, builder.Configuration);
builder.Services.AddHealthChecks()
    .AddCheck<MortgageApiHealthCheck>("mortgage-api", tags: ["deep"])
    .AddCheck<CustomerSessionHealthCheck>("customer-session-store", tags: ["deep"])
    .AddCheck<MortgageDependencyHealthCheck>("mortgage-dependencies", tags: ["dependencies"]);
var sessionProvider = builder.Configuration["Session:Provider"] ?? "Memory";
if (string.Equals(sessionProvider, "Redis", StringComparison.OrdinalIgnoreCase))
{
    builder.Services.AddStackExchangeRedisCache(options =>
    {
        options.Configuration = builder.Configuration.GetConnectionString("Redis")
            ?? throw new InvalidOperationException("ConnectionStrings:Redis is required when Session:Provider is Redis.");
        options.InstanceName = "pd-mortgages:";
    });
}
else if (string.Equals(sessionProvider, "SqlServer", StringComparison.OrdinalIgnoreCase))
{
    var sessionConnectionString = builder.Configuration.GetConnectionString("customersessions")
        ?? throw new InvalidOperationException("ConnectionStrings:customersessions is required when Session:Provider is SqlServer.");
    builder.Services.AddDbContext<CustomerSessionDbContext>(options => options.UseSqlServer(sessionConnectionString));
    builder.Services.AddDistributedSqlServerCache(options =>
    {
        options.ConnectionString = sessionConnectionString;
        options.SchemaName = "dbo";
        options.TableName = "MortgageSessionCache";
    });
}
else if (string.Equals(sessionProvider, "Memory", StringComparison.OrdinalIgnoreCase))
{
    builder.Services.AddDistributedMemoryCache();
}
else
{
    throw new InvalidOperationException($"Session provider '{sessionProvider}' is not supported.");
}
builder.Services.AddSession(options =>
{
    options.IdleTimeout = TimeSpan.FromDays(30);
    options.Cookie.Name = ".PDMortgages.Session";
    options.Cookie.HttpOnly = true;
    options.Cookie.IsEssential = true;
    options.Cookie.MaxAge = TimeSpan.FromDays(30);
    options.Cookie.SameSite = SameSiteMode.Lax;
});

builder.Services.AddHttpContextAccessor();
builder.Services.AddScoped<IWizardSession, WizardSession>();
builder.Services.AddSingleton<WizardViewModelFactory>();
builder.Services.AddSingleton<IDocumentUploadValidator, DocumentUploadValidator>();
builder.Services.AddScoped<IMortgageApiCredentials, CustomerMortgageApiCredentials>();
builder.Services.AddMortgageApiClient(builder.Configuration, builder.Environment);

var app = builder.Build();
var operatorHealthCheckKey = app.Services.GetRequiredService<OperatorHealthCheckKey>();
if (string.Equals(sessionProvider, "SqlServer", StringComparison.OrdinalIgnoreCase) &&
    builder.Configuration.GetValue<bool>("Session:RunMigrationsOnStartup"))
{
    await using var scope = app.Services.CreateAsyncScope();
    await scope.ServiceProvider.GetRequiredService<CustomerSessionDbContext>().Database.MigrateAsync();
}

if (!app.Environment.IsDevelopment())
{
    app.UseExceptionHandler("/Home/Error");
    app.UseHsts();
}

app.UseCorrelationId();
app.UseHttpsRedirection();
app.UseMiddleware<RequestTelemetryMiddleware>();
app.UseMiddleware<TemporaryUnavailableMiddleware>();
app.UseStaticFiles();
app.UseRouting();
app.UseRateLimiter();
app.UseWhen(context => context.Request.Path.StartsWithSegments("/health/deep") ||
                       context.Request.Path.StartsWithSegments("/health/dependencies"),
    branch => branch.Use(operatorHealthCheckKey.InvokeAsync));
app.UseWhen(context => !context.Request.Path.StartsWithSegments("/health"), branch =>
{
    branch.UseSession();
    branch.UseMiddleware<ReliableSessionMiddleware>();
});
app.UseAuthentication();
app.UseAuthorization();

app.MapControllerRoute(
    name: "default",
    pattern: "{controller=Home}/{action=Index}/{id?}");
app.MapHealthChecks("/health/live", new HealthCheckOptions
{
    Predicate = _ => false
});
app.MapHealthChecks("/health/ready", new HealthCheckOptions
{
    Predicate = _ => false
});
app.MapHealthChecks("/health/dependencies", new HealthCheckOptions
{
    Predicate = check => check.Tags.Contains("dependencies")
}).RequireRateLimiting("dependency-check");
app.MapHealthChecks("/health/deep", new HealthCheckOptions
{
    Predicate = check => check.Tags.Contains("deep")
}).RequireRateLimiting("dependency-check");

app.Run();

public partial class Program { }
