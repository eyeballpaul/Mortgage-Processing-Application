using System.Security.Claims;
using PD.Mortgages.Abstractions.Security;
using PD.Mortgages.Application.Security;

namespace PD.Mortgages.Api.Security;

public sealed class MortgageApiActor(IHttpContextAccessor accessor, IConfiguration configuration) : ICustomerAccountActor
{
    private HttpContext Context => accessor.HttpContext ?? throw new InvalidOperationException("An HTTP request is required.");
    public bool IsStaff => MortgageCallerAuthorization.IsStaff(Context.User, configuration);
    public bool IsAuthenticated => IsStaff || AccountId is not null;
    public string? DisplayName
    {
        get
        {
            if (!IsStaff) return null;
            var name = Context.User.FindFirstValue("name")?.Trim();
            return !string.IsNullOrEmpty(name) && name.Length <= 200 ? name : null;
        }
    }
    public string? SessionId
    {
        get
        {
            if (!MortgageCallerAuthorization.IsCustomer(Context.User, configuration) ||
                Context.Request.Headers["X-Mortgage-Session"].Count != 1)
                return null;
            var value = Context.Request.Headers["X-Mortgage-Session"].ToString();
            return value.StartsWith("session:", StringComparison.Ordinal) &&
                Guid.TryParseExact(value["session:".Length..], "N", out var sessionId)
                ? $"session:{sessionId:N}" : null;
        }
    }

    public string? AccountId
    {
        get
        {
            if (!MortgageCallerAuthorization.IsCustomer(Context.User, configuration) ||
                Context.Request.Headers["X-Mortgage-Account"].Count != 1)
                return null;
            var parts = Context.Request.Headers["X-Mortgage-Account"].ToString().Split(':');
            return parts.Length == 3 && parts[0] == "account" &&
                Guid.TryParse(parts[1], out var tenantId) && tenantId != Guid.Empty &&
                Guid.TryParse(parts[2], out var objectId) && objectId != Guid.Empty
                ? $"account:{tenantId:D}:{objectId:D}" : null;
        }
    }
    public string? SubjectId
    {
        get
        {
            if (IsStaff &&
                Guid.TryParse(Context.User.FindFirstValue("tid"), out var tenantId) &&
                Guid.TryParse(Context.User.FindFirstValue("oid"), out var objectId))
            {
                return $"{tenantId:D}:{objectId:D}";
            }

            return AccountId ?? SessionId;
        }
    }
}
