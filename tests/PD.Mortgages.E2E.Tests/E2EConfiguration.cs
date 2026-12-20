namespace PD.Mortgages.E2E.Tests;

internal static class E2EConfiguration
{
    public static Uri GetBaseUri(string variableName)
    {
        var value = Environment.GetEnvironmentVariable(variableName);
        if (!Uri.TryCreate(value, UriKind.Absolute, out var uri) ||
            (!string.Equals(uri.Scheme, Uri.UriSchemeHttps, StringComparison.OrdinalIgnoreCase) &&
             !(string.Equals(uri.Scheme, Uri.UriSchemeHttp, StringComparison.OrdinalIgnoreCase) && uri.IsLoopback)) ||
            !string.IsNullOrEmpty(uri.UserInfo) ||
            uri.AbsolutePath != "/" ||
            !string.IsNullOrEmpty(uri.Query) ||
            !string.IsNullOrEmpty(uri.Fragment))
        {
            throw new InvalidOperationException(
                $"{variableName} must be an HTTPS application origin (HTTP is allowed only for localhost), without credentials, path, query or fragment.");
        }

        return uri;
    }
}
