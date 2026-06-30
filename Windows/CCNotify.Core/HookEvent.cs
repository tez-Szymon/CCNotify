using System.Text.Json;
using System.Text.Json.Serialization;

namespace CCNotify.Core;

public sealed record HookEvent(
    Guid Id,
    string SessionId,
    string WorkingDirectory,
    string NotificationType,
    string Message,
    long TargetWindow,
    DateTimeOffset ReceivedAt,
    bool FromWsl = false)
{
    [JsonIgnore]
    public string ProjectName
    {
        get
        {
            var path = WorkingDirectory.TrimEnd('/', '\\');
            var separator = Math.Max(path.LastIndexOf('/'), path.LastIndexOf('\\'));
            var name = separator >= 0 ? path[(separator + 1)..] : path;
            return name.Length > 0 ? name : WorkingDirectory;
        }
    }

    [JsonIgnore]
    public string Title => NotificationType switch
    {
        "permission_prompt" => "Claude needs permission",
        "idle_prompt" => "Claude is waiting for you",
        _ => "Claude Code needs attention"
    };

    public static HookEvent? FromHookPayload(string json, long targetWindow, bool fromWsl = false)
    {
        try
        {
            using var document = JsonDocument.Parse(json);
            var root = document.RootElement;
            if (!root.TryGetProperty("session_id", out var session) ||
                !root.TryGetProperty("cwd", out var cwd)) return null;

            var type = root.TryGetProperty("notification_type", out var notificationType)
                ? notificationType.GetString() ?? "unknown"
                : "unknown";
            var fallback = type == "permission_prompt"
                ? "Claude Code needs your permission to continue."
                : "Claude Code has finished and is waiting for your next prompt.";
            var message = root.TryGetProperty("message", out var messageElement)
                ? messageElement.GetString() ?? fallback
                : fallback;

            return new HookEvent(
                Guid.NewGuid(),
                session.GetString()!,
                cwd.GetString()!,
                type,
                message,
                targetWindow,
                DateTimeOffset.UtcNow,
                fromWsl);
        }
        catch (JsonException)
        {
            return null;
        }
    }
}
