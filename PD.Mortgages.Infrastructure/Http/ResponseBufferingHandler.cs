namespace PD.Mortgages.Infrastructure.Http;

/// <summary>
/// Reads the response body inside the resilience pipeline so attempt and total timeouts cover the body as well
/// as the headers, and caps the accepted size of an upstream service response.
/// </summary>
public sealed class ResponseBufferingHandler : DelegatingHandler
{
    private const long MaximumResponseBytes = 65_536;

    protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
    {
        var response = await base.SendAsync(request, cancellationToken);
        try
        {
            await response.Content.LoadIntoBufferAsync(MaximumResponseBytes, cancellationToken);
            return response;
        }
        catch
        {
            response.Dispose();
            throw;
        }
    }
}
