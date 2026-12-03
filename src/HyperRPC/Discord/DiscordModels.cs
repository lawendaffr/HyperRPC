using System.Text.Json.Serialization;

namespace HyperRPC.Discord;

internal enum DiscordOpcode : int
{
    Handshake = 0,
    Frame = 1,
    Close = 2,
    Ping = 3,
    Pong = 4,
}

internal sealed record DiscordHandshakePayload(
    [property: JsonPropertyName("v")] int Version,
    [property: JsonPropertyName("client_id")] string ClientId);

internal sealed record DiscordFramePayload(
    [property: JsonPropertyName("cmd")] string Command,
    [property: JsonPropertyName("args")] DiscordSetActivityArgs Args,
    [property: JsonPropertyName("nonce")] string Nonce);

internal sealed record DiscordSetActivityArgs(
    [property: JsonPropertyName("pid")] int ProcessId,
    [property: JsonPropertyName("activity")] DiscordActivityPayload? Activity);

public sealed record DiscordActivityPayload
{
    [JsonPropertyName("details")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? Details { get; init; }

    [JsonPropertyName("state")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? State { get; init; }

    [JsonPropertyName("timestamps")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public DiscordTimestamps? Timestamps { get; init; }

    [JsonPropertyName("assets")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public DiscordAssets? Assets { get; init; }

    [JsonPropertyName("instance")]
    public bool Instance { get; init; }

    public static string? SanitizeDiscordText(string? value)
    {
        if (string.IsNullOrWhiteSpace(value))
        {
            return null;
        }

        string trimmed = value.Trim();
        if (trimmed.Length == 1)
        {
            trimmed += " ";
        }
        else if (trimmed.Length > 128)
        {
            trimmed = string.Concat(trimmed.AsSpan(0, 125), "...");
        }

        return trimmed;
    }
}

public sealed record DiscordTimestamps(
    [property: JsonPropertyName("start")] long Start);

public sealed record DiscordAssets
{
    [JsonPropertyName("large_image")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? LargeImage { get; init; }

    [JsonPropertyName("large_text")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? LargeText { get; init; }

    [JsonPropertyName("small_image")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? SmallImage { get; init; }

    [JsonPropertyName("small_text")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? SmallText { get; init; }
}

[JsonSourceGenerationOptions(DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull)]
[JsonSerializable(typeof(DiscordHandshakePayload))]
[JsonSerializable(typeof(DiscordFramePayload))]
internal partial class DiscordRpcJsonContext : JsonSerializerContext;
