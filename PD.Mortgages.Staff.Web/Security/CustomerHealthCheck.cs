namespace PD.Mortgages.Staff.Web.Security;

public sealed class CustomerHealthCheck(HttpClient client, IConfiguration configuration, ILogger<CustomerHealthCheck> logger)
{
    public async Task<string> RunAsync(CancellationToken cancellationToken)
    {
        var host = configuration["CustomerHealth:Host"];
        var key = configuration["CustomerHealth:OperatorKey"];
        if (string.IsNullOrEmpty(host) || string.IsNullOrEmpty(key))
            return "Customer health checking is not configured. Contact the deployment administrator.";

        if (key.Length != 64 || !key.All(Uri.IsHexDigit) ||
            Uri.CheckHostName(host) != UriHostNameType.Dns ||
            !host.EndsWith(".azurecontainerapps.io", StringComparison.OrdinalIgnoreCase))
            return "Customer health checking is misconfigured. Contact the deployment administrator.";

        using var request = new HttpRequestMessage(HttpMethod.Get, new UriBuilder(Uri.UriSchemeHttps, host) { Path = "/health/deep" }.Uri);
        request.Headers.Add("X-Operator-Key", key);
        try
        {
            using var response = await client.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, cancellationToken);
            return response.StatusCode switch
            {
                System.Net.HttpStatusCode.OK => "Healthy: the customer deep health check passed.",
                System.Net.HttpStatusCode.Forbidden => "Failed (HTTP 403): the customer operator key was rejected.",
                System.Net.HttpStatusCode.ServiceUnavailable => "Failed (HTTP 503): a dependency is unhealthy or customer health checking is not configured.",
                System.Net.HttpStatusCode.TooManyRequests => "Failed (HTTP 429): the customer check is rate limited. Wait and try again.",
                _ => $"Failed (HTTP {(int)response.StatusCode}): check the customer application logs."
            };
        }
        catch (HttpRequestException)
        {
            logger.LogWarning("The customer deep health check could not connect.");
            return "Failed: could not connect to the customer application. Check its availability and logs.";
        }
        catch (OperationCanceledException) when (!cancellationToken.IsCancellationRequested)
        {
            logger.LogWarning("The customer deep health check timed out.");
            return "Failed: the customer health check timed out. Cold starts may take time; check the logs and retry.";
        }
    }
}
