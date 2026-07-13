using System.Text.Json;
using System.Text.Json.Serialization;

namespace CCNotify.Core;

[JsonConverter(typeof(AgentEventTypeConverter))]
public enum AgentEventType
{
    NeedsAction,
    Completed,
    Failed,
    Status
}

[JsonConverter(typeof(AgentEventSeverityConverter))]
public enum AgentEventSeverity
{
    Informational,
    Attention,
    Error
}

[JsonConverter(typeof(AgentEnvironmentConverter))]
public enum AgentEnvironment
{
    MacOS,
    Windows,
    Wsl
}

[JsonConverter(typeof(RoutingConfidenceConverter))]
public enum RoutingConfidence
{
    None,
    Application,
    Window,
    Session
}

public sealed record AgentEventSource(
    AgentEnvironment Environment,
    string? Distribution = null);

public sealed record AgentEventTarget(
    string? Terminal,
    string? Tty,
    string? WindowToken,
    RoutingConfidence RoutingConfidence);

public sealed record AgentEvent(
    int SchemaVersion,
    Guid EventId,
    string Provider,
    AgentEventType EventType,
    AgentEventSeverity Severity,
    string SessionId,
    string ProjectPath,
    string ProjectName,
    DateTimeOffset OccurredAt,
    AgentEventSource Source,
    AgentEventTarget Target,
    string Message)
{
    public const int CurrentSchemaVersion = 1;

    [JsonIgnore]
    public string Title => EventType switch
    {
        AgentEventType.NeedsAction => $"{ProviderDisplayName} needs attention",
        AgentEventType.Completed => $"{ProviderDisplayName} is ready",
        AgentEventType.Failed => $"{ProviderDisplayName} failed",
        _ => $"{ProviderDisplayName} update"
    };

    [JsonIgnore]
    public string DeduplicationKey => $"{Provider}:{SessionId}:{EventType.ToWireValue()}";

    [JsonIgnore]
    public string ProviderDisplayName => Provider switch
    {
        "claude" => "Claude Code",
        "opencode" => "OpenCode",
        "gemini" => "Gemini CLI",
        "codex" => "Codex",
        _ => Provider
    };

    public static string ProjectNameFromPath(string path)
    {
        var trimmed = path.TrimEnd('/', '\\');
        var separator = Math.Max(trimmed.LastIndexOf('/'), trimmed.LastIndexOf('\\'));
        var name = separator >= 0 ? trimmed[(separator + 1)..] : trimmed;
        return name.Length > 0 ? name : path;
    }

    public static AgentEvent Create(
        string provider,
        AgentEventType eventType,
        string sessionId,
        string projectPath,
        string message,
        AgentEventSource source,
        AgentEventTarget target,
        Guid? eventId = null,
        DateTimeOffset? occurredAt = null)
        => new(
            CurrentSchemaVersion,
            eventId ?? Guid.NewGuid(),
            provider,
            eventType,
            eventType.DefaultSeverity(),
            sessionId.Length <= 200 ? sessionId : sessionId[..200],
            projectPath.Length <= 4096 ? projectPath : projectPath[..4096],
            ProjectNameFromPath(projectPath) is { } projectName && projectName.Length > 100
                ? projectName[..100]
                : ProjectNameFromPath(projectPath),
            occurredAt ?? DateTimeOffset.UtcNow,
            source,
            target,
            message.Length <= 240 ? message : message[..240]);
}

public static class AgentEventTypeExtensions
{
    public static AgentEventSeverity DefaultSeverity(this AgentEventType type) => type switch
    {
        AgentEventType.NeedsAction => AgentEventSeverity.Attention,
        AgentEventType.Failed => AgentEventSeverity.Error,
        _ => AgentEventSeverity.Informational
    };

    public static string ToWireValue(this AgentEventType type) => type switch
    {
        AgentEventType.NeedsAction => "needs_action",
        AgentEventType.Completed => "completed",
        AgentEventType.Failed => "failed",
        AgentEventType.Status => "status",
        _ => throw new ArgumentOutOfRangeException(nameof(type))
    };
}

public static class AgentEventJson
{
    public static JsonSerializerOptions Options { get; } = new(JsonSerializerDefaults.Web)
    {
        WriteIndented = false
    };

    public static AgentEvent? Deserialize(string json)
    {
        var result = JsonSerializer.Deserialize<AgentEvent>(json, Options);
        return result is { SchemaVersion: AgentEvent.CurrentSchemaVersion } ? result : null;
    }

    public static string Serialize(AgentEvent agentEvent)
        => JsonSerializer.Serialize(agentEvent, Options);
}

internal abstract class WireEnumConverter<T> : JsonConverter<T> where T : struct, Enum
{
    protected abstract IReadOnlyDictionary<T, string> Values { get; }

    public override T Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options)
    {
        var value = reader.GetString();
        foreach (var item in Values)
            if (item.Value == value) return item.Key;
        throw new JsonException($"Unknown {typeof(T).Name} value '{value}'.");
    }

    public override void Write(Utf8JsonWriter writer, T value, JsonSerializerOptions options)
    {
        if (!Values.TryGetValue(value, out var encoded)) throw new JsonException($"Unknown {typeof(T).Name} value.");
        writer.WriteStringValue(encoded);
    }
}

internal sealed class AgentEventTypeConverter : WireEnumConverter<AgentEventType>
{
    protected override IReadOnlyDictionary<AgentEventType, string> Values { get; } =
        new Dictionary<AgentEventType, string>
        {
            [AgentEventType.NeedsAction] = "needs_action",
            [AgentEventType.Completed] = "completed",
            [AgentEventType.Failed] = "failed",
            [AgentEventType.Status] = "status"
        };
}

internal sealed class AgentEventSeverityConverter : WireEnumConverter<AgentEventSeverity>
{
    protected override IReadOnlyDictionary<AgentEventSeverity, string> Values { get; } =
        new Dictionary<AgentEventSeverity, string>
        {
            [AgentEventSeverity.Informational] = "informational",
            [AgentEventSeverity.Attention] = "attention",
            [AgentEventSeverity.Error] = "error"
        };
}

internal sealed class AgentEnvironmentConverter : WireEnumConverter<AgentEnvironment>
{
    protected override IReadOnlyDictionary<AgentEnvironment, string> Values { get; } =
        new Dictionary<AgentEnvironment, string>
        {
            [AgentEnvironment.MacOS] = "macos",
            [AgentEnvironment.Windows] = "windows",
            [AgentEnvironment.Wsl] = "wsl"
        };
}

internal sealed class RoutingConfidenceConverter : WireEnumConverter<RoutingConfidence>
{
    protected override IReadOnlyDictionary<RoutingConfidence, string> Values { get; } =
        new Dictionary<RoutingConfidence, string>
        {
            [RoutingConfidence.None] = "none",
            [RoutingConfidence.Application] = "application",
            [RoutingConfidence.Window] = "window",
            [RoutingConfidence.Session] = "session"
        };
}
