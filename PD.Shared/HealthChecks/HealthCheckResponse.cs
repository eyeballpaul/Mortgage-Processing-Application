using System.Text.Json.Serialization;

namespace PD.Shared.HealthChecks;

[JsonSerializable]
public sealed record HealthCheckResponse
{
    [JsonPropertyName("status")]
    public string Status { get; init; } = "Healthy";

    [JsonPropertyName("timestamp")]
    public DateTime Timestamp { get; init; } = DateTime.UtcNow;

    [JsonPropertyName("checks")]
    public Dictionary<string, ComponentHealth> Checks { get; init; } = new();

    [JsonPropertyName("version")]
    public string? Version { get; init; }

    [JsonPropertyName("buildTime")]
    public DateTime? BuildTime { get; init; }

    [JsonPropertyName("runtime")]
    public string? Runtime { get; init; }

    [JsonPropertyName("environment")]
    public string? Environment { get; init; }

    [JsonPropertyName("uptime")]
    public TimeSpan? Uptime { get; init; }
}

[JsonSerializable]
public sealed record ComponentHealth
{
    [JsonPropertyName("status")]
    public string Status { get; init; } = "Healthy";

    [JsonPropertyName("responseTime")]
    public long? ResponseTimeMs { get; init; }

    [JsonPropertyName("lastChecked")]
    public DateTime LastChecked { get; init; } = DateTime.UtcNow;

    [JsonPropertyName("details")]
    public Dictionary<string, object>? Details { get; init; }

    [JsonPropertyName("error")]
    public string? Error { get; init; }
}
