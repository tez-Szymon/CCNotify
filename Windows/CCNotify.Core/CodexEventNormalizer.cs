using System.Text.Json;

namespace CCNotify.Core;

public static class CodexEventNormalizer
{
    public static AgentEvent? Normalize(
        string json,
        AgentEventTarget target,
        AgentEventSource source,
        DateTimeOffset? occurredAt = null)
    {
        try
        {
            using var document = JsonDocument.Parse(json);
            var root = document.RootElement;
            if (!String(root, "type", out var type) || type != "agent-turn-complete" ||
                !String(root, "cwd", out var projectPath)) return null;
            var sessionId = String(root, "thread-id", out var threadId)
                ? threadId
                : $"codex:{projectPath}";
            var eventId = String(root, "turn-id", out var turnId) && Guid.TryParse(turnId, out var parsed)
                ? parsed
                : Guid.NewGuid();
            return AgentEvent.Create(
                "codex", AgentEventType.Completed, sessionId, projectPath,
                "Codex finished and is ready for your next prompt.", source, target,
                eventId, occurredAt);
        }
        catch (JsonException) { return null; }
    }

    private static bool String(JsonElement root, string property, out string value)
    {
        value = "";
        return root.TryGetProperty(property, out var element) &&
               element.ValueKind == JsonValueKind.String &&
               !string.IsNullOrEmpty(value = element.GetString()!);
    }
}
