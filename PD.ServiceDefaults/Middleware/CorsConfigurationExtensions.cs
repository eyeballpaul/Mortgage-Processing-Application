using Microsoft.AspNetCore.Builder;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;

namespace PD.ServiceDefaults.Middleware;

/// <summary>
/// CORS configuration for mortgage processing APIs.
/// </summary>
public sealed class CorsSettings
{
    public const string SectionName = "CorsSettings";
    
    /// <summary>
    /// Whether CORS is enabled
    /// </summary>
    public bool Enabled { get; set; } = true;

    /// <summary>
    /// Allowed origins (comma-separated or array in appsettings)
    /// </summary>
    public string[]? AllowedOrigins { get; set; }

    /// <summary>
    /// Allowed HTTP methods
    /// </summary>
    public string[]? AllowedMethods { get; set; } = ["GET", "POST", "PUT", "DELETE", "OPTIONS", "PATCH"];

    /// <summary>
    /// Allowed headers
    /// </summary>
    public string[]? AllowedHeaders { get; set; } = ["Content-Type", "Authorization", "X-Requested-With", "X-ClientId"];

    /// <summary>
    /// Headers exposed to the client
    /// </summary>
    public string[]? ExposedHeaders { get; set; } = ["X-Total-Count", "X-Page-Count", "Retry-After"];

    /// <summary>
    /// Whether credentials are allowed
    /// </summary>
    public bool AllowCredentials { get; set; } = false;

    /// <summary>
    /// Max age for CORS preflight caching in seconds
    /// </summary>
    public int MaxAge { get; set; } = 3600;
}

/// <summary>
/// Extension methods for CORS configuration.
/// </summary>
public static class CorsConfigurationExtensions
{
    private const string MortgageApiCorsPolicy = "MortgageApiCors";

    /// <summary>
    /// Adds CORS services configured from appsettings.
    /// </summary>
    public static IServiceCollection AddMortgageApiCors(this IServiceCollection services, IConfiguration configuration)
    {
        var corsSettings = new CorsSettings();
        configuration.GetSection(CorsSettings.SectionName).Bind(corsSettings);

        if (!corsSettings.Enabled)
        {
            return services;
        }

        // Set defaults if not configured
        var allowedOrigins = corsSettings.AllowedOrigins ?? GetDefaultOrigins(configuration);
        
        services.AddCors(options =>
        {
            options.AddPolicy(MortgageApiCorsPolicy, builder =>
            {
                builder
                    .WithOrigins(allowedOrigins)
                    .WithMethods(corsSettings.AllowedMethods ?? [])
                    .WithHeaders(corsSettings.AllowedHeaders ?? [])
                    .WithExposedHeaders(corsSettings.ExposedHeaders ?? []);
                
                // Set preflight cache max age
                builder.SetPreflightMaxAge(TimeSpan.FromSeconds(corsSettings.MaxAge));

                if (corsSettings.AllowCredentials)
                {
                    builder.AllowCredentials();
                }
            });
        });

        return services;
    }

    /// <summary>
    /// Uses the CORS middleware configured from appsettings.
    /// </summary>
    public static IApplicationBuilder UseMortgageApiCors(this IApplicationBuilder app, IConfiguration configuration)
    {
        var corsSettings = new CorsSettings();
        configuration.GetSection(CorsSettings.SectionName).Bind(corsSettings);

        if (corsSettings.Enabled)
        {
            app.UseCors(MortgageApiCorsPolicy);
        }

        return app;
    }

    private static string[] GetDefaultOrigins(IConfiguration configuration)
    {
        var environment = configuration["ASPNETCORE_ENVIRONMENT"] ?? "Production";

        return environment.Equals("Development", StringComparison.OrdinalIgnoreCase)
            ? new[] { "http://localhost:3000", "http://localhost:5000", "http://localhost:5173", "https://localhost:5173" }
            : new[] { "https://mortgages.example.com" };
    }
}
