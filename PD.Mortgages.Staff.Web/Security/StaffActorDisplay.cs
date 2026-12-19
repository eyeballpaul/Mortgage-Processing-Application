using System.Security.Claims;

namespace PD.Mortgages.Staff.Web.Security;

public static class StaffActorDisplay
{
    public static string Format(string? actorId, string? displayName, ClaimsPrincipal user)
    {
        if (actorId is null) return "Customer";
        if (actorId == "fictional-prototype-seed") return "Demo data";
        if (actorId.StartsWith("system:", StringComparison.Ordinal)) return "System";
        if (actorId.StartsWith("account:", StringComparison.Ordinal) ||
            actorId.StartsWith("session:", StringComparison.Ordinal)) return "Customer";
        if (!string.IsNullOrWhiteSpace(displayName)) return displayName;
        if (Guid.TryParse(user.FindFirstValue(StaffAuthorization.TenantIdClaim), out var tenant) &&
            Guid.TryParse(user.FindFirstValue(StaffAuthorization.ObjectIdClaim), out var subject) &&
            string.Equals(actorId, $"{tenant:D}:{subject:D}", StringComparison.OrdinalIgnoreCase))
            return user.FindFirstValue("name") ?? user.Identity?.Name ?? "Staff member";
        return "Staff member unavailable";
    }
}
