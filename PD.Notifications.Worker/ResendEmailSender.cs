using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using PD.Mortgages.Events;

namespace PD.Notifications.Worker;

internal enum SendStatus { Accepted, Retry, QuotaExceeded, Rejected }
internal sealed record SendResult(SendStatus Status, string? MessageId = null, TimeSpan? RetryAfter = null);

internal sealed class ResendEmailSender(HttpClient client, ResendOptions options)
{
    private const string Subject = "Prototype mortgage submission";
    private const string Body = "A fictional mortgage application was submitted to the prototype.";
    private readonly string payload = JsonSerializer.Serialize(new
    {
        from = options.From,
        to = new[] { options.Recipient },
        subject = Subject,
        text = Body
    });

    public string PayloadHash => Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(payload)));

    public async Task<SendResult> SendAsync(SubmissionMessage message, CancellationToken cancellationToken)
    {
        using var request = new HttpRequestMessage(HttpMethod.Post, "https://api.resend.com/emails");
        request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", options.ApiKey);
        request.Headers.Add("Idempotency-Key", $"submission/{message.EventId:D}");
        request.Content = new StringContent(payload, Encoding.UTF8, "application/json");
        using var response = await client.SendAsync(request, cancellationToken);
        if (response.IsSuccessStatusCode)
        {
            var result = await response.Content.ReadFromJsonAsync<ResendResponse>(cancellationToken);
            if (string.IsNullOrWhiteSpace(result?.Id) || result.Id.Length > 128)
                throw new InvalidDataException("Resend returned an invalid acceptance response; the outcome is uncertain.");
            return new(SendStatus.Accepted, result.Id);
        }
        if (response.StatusCode == HttpStatusCode.TooManyRequests)
        {
            var error = await response.Content.ReadFromJsonAsync<ResendError>(cancellationToken);
            if (error?.Name is "daily_quota_exceeded" or "monthly_quota_exceeded")
                return new(SendStatus.QuotaExceeded);
            var retryAfter = response.Headers.RetryAfter;
            return new(SendStatus.Retry, RetryAfter: retryAfter?.Delta ??
                (retryAfter?.Date is { } date ? date - DateTimeOffset.UtcNow : null));
        }
        return (int)response.StatusCode >= 500
            ? new(SendStatus.Retry)
            : new(SendStatus.Rejected);
    }

    private sealed record ResendResponse(string? Id);
    private sealed record ResendError(string? Name);
}
