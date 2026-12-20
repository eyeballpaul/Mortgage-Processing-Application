using System.Net.Http.Headers;
using Azure.Core;
using Azure.Identity;
using PD.Mortgages.Client;
using PD.Mortgages.Customer.Web.Services;
using System.Security.Claims;

namespace PD.Mortgages.Customer.Web.Security;

public sealed class CustomerMortgageApiCredentials(
    IWizardSession session, IConfiguration configuration, IHostEnvironment environment,
    IHttpContextAccessor accessor) : IMortgageApiCredentials
{
    private static readonly TokenCredential Credential = new DefaultAzureCredential();

    public async Task ApplyAsync(HttpRequestMessage request, CancellationToken cancellationToken)
    {
        var developmentKey = configuration["MortgageApi:DevelopmentKey"];
        if (environment.IsDevelopment() && !string.IsNullOrWhiteSpace(developmentKey))
        {
            request.Headers.Add("X-Development-Api-Key", developmentKey);
        }
        else
        {
            var scope = configuration["MortgageApi:Scope"]
                ?? throw new InvalidOperationException("MortgageApi:Scope is required.");
            var token = await Credential.GetTokenAsync(new TokenRequestContext([scope]), cancellationToken);
            request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", token.Token);
        }
        request.Headers.Add("X-Mortgage-Session", session.ActorId);
        var user = accessor.HttpContext?.User;
        if (user?.Identity?.IsAuthenticated == true)
        {
            var tenantClaim = user.FindFirstValue("tid") ??
                user.FindFirstValue("http://schemas.microsoft.com/identity/claims/tenantid");
            var objectClaim = user.FindFirstValue("oid") ??
                user.FindFirstValue("http://schemas.microsoft.com/identity/claims/objectidentifier");
            if (!Guid.TryParse(tenantClaim, out var tenantId) || tenantId == Guid.Empty ||
                !Guid.TryParse(objectClaim, out var objectId) || objectId == Guid.Empty ||
                !Guid.TryParse(configuration["CustomerIdentity:TenantId"], out var configuredTenant) ||
                tenantId != configuredTenant)
                throw new UnauthorizedAccessException("The customer identity is not valid for this tenant.");
            request.Headers.Add("X-Mortgage-Account", $"account:{tenantId:D}:{objectId:D}");
        }
    }
}
