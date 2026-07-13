using System.Text.Json;

namespace CCNotify.Core;

public static class GeminiEventNormalizer
{
    public static AgentEvent? Normalize(
        string json,
        AgentEventTarget target,
        AgentEventSource source,
        DateTimeOffset? fallbackDate = null)
    {
        try
        {
            using var document = JsonDocument.Parse(json);
            var root = document.RootElement;
            if (!String(root, "session_id", out var sessionId) ||
                !String(root, "cwd", out var projectPath) ||
                !String(root, "hook_event_name", out var hookEvent)) return null;
            var classification = hookEvent switch
            {
                "Notification" when String(root, "notification_type", out var type) && type == "ToolPermission"
                    => (AgentEventType.NeedsAction, "Gemini CLI needs permission to continue."),
                "Notification" => (AgentEventType.Status, "Gemini CLI status changed."),
                "AfterAgent" => (AgentEventType.Completed, "Gemini CLI finished and is ready for your next prompt."),
                "SessionEnd" => (AgentEventType.Status, "Gemini CLI session ended."),
                _ => ((AgentEventType Type, string Message)?)null
            };
            if (classification is null) return null;
            var occurredAt = String(root, "timestamp", out var timestamp) &&
                             DateTimeOffset.TryParse(timestamp, out var parsed)
                ? parsed
                : fallbackDate;
            return AgentEvent.Create(
                "gemini", classification.Value.Type, sessionId, projectPath,
                classification.Value.Message, source, target, occurredAt: occurredAt);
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
