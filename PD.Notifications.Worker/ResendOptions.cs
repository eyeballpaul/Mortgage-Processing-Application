using System.Net.Mail;
using Microsoft.Extensions.Configuration;

namespace PD.Notifications.Worker;

internal sealed record ResendOptions(string ApiKey, string From, string Recipient, int DailyLimit)
{
    public static ResendOptions FromConfiguration(IConfiguration configuration)
    {
        var apiKey = configuration["Notifications:Resend:ApiKey"];
        var from = configuration["Notifications:Resend:From"];
        var recipient = configuration["Notifications:Resend:Recipient"];
        var limit = configuration.GetValue<int?>("Notifications:Resend:DailyLimit");
        if (string.IsNullOrWhiteSpace(apiKey) || apiKey.Any(char.IsWhiteSpace))
            throw new InvalidOperationException("Notifications:Resend:ApiKey must be configured.");
        if (!IsBareAddress(from) || !IsBareAddress(recipient))
            throw new InvalidOperationException("Resend sender and demo recipient must be single email addresses.");
        if (limit is null or < 1 or > 100)
            throw new InvalidOperationException("Notifications:Resend:DailyLimit must be between 1 and 100.");
        return new(apiKey, from!, recipient!, limit.Value);
    }

    private static bool IsBareAddress(string? value) =>
        !string.IsNullOrWhiteSpace(value) && MailAddress.TryCreate(value, out var address) &&
        string.Equals(address.Address, value, StringComparison.OrdinalIgnoreCase);
}
