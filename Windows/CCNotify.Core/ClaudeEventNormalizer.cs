using System.Text.Json;

namespace CCNotify.Core;

public static class ClaudeEventNormalizer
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
            if (!String(root, "session_id", out var sessionId) ||
                !String(root, "cwd", out var projectPath)) return null;
            var hookEvent = String(root, "hook_event_name", out var name) ? name : "Notification";
            var classification = Classify(hookEvent, root);
            if (classification is null) return null;
            var eventId = String(root, "prompt_id", out var promptId) && Guid.TryParse(promptId, out var parsed)
                ? parsed
                : Guid.NewGuid();
            return AgentEvent.Create(
                "claude", classification.Value.Type, sessionId, projectPath,
                classification.Value.Message, source, target, eventId, occurredAt);
        }
        catch (JsonException) { return null; }
    }

    private static (AgentEventType Type, string Message)? Classify(string hookEvent, JsonElement root)
        => hookEvent switch
        {
            "PermissionRequest" => (AgentEventType.NeedsAction, "Claude Code needs permission to continue."),
            "Stop" when HasItems(root, "background_tasks") || HasItems(root, "session_crons")
                => (AgentEventType.Status, "Claude Code is waiting for background work."),
            "Stop" => (AgentEventType.Completed, "Claude Code finished and is ready for your next prompt."),
            "StopFailure" => (AgentEventType.Failed, FailureMessage(root)),
            "Notification" => Notification(root),
            _ => null
        };

    private static (AgentEventType Type, string Message)? Notification(JsonElement root)
    {
        if (!String(root, "notification_type", out var type)) return null;
        return type switch
        {
            "permission_prompt" or "elicitation_dialog" or "agent_needs_input"
                => (AgentEventType.NeedsAction, "Claude Code needs your input."),
            "idle_prompt" or "agent_completed"
                => (AgentEventType.Completed, "Claude Code finished and is ready for your next prompt."),
            "auth_success" or "elicitation_complete" or "elicitation_response"
                => (AgentEventType.Status, "Claude Code status changed."),
            _ => null
        };
    }

    private static string FailureMessage(JsonElement root)
    {
        var error = String(root, "error", out var value) ? value : "unknown";
        return error switch
        {
            "rate_limit" => "Claude Code stopped because the rate limit was reached.",
            "overloaded" => "Claude Code stopped because the service is overloaded.",
            "authentication_failed" or "oauth_org_not_allowed" => "Claude Code stopped because authentication failed.",
            "billing_error" => "Claude Code stopped because of a billing error.",
            "model_not_found" => "Claude Code stopped because the model is unavailable.",
            "max_output_tokens" => "Claude Code stopped after reaching its output limit.",
            _ => "Claude Code could not complete the turn."
        };
    }

    private static bool String(JsonElement root, string property, out string value)
    {
        value = "";
        return root.TryGetProperty(property, out var element) &&
               element.ValueKind == JsonValueKind.String &&
               !string.IsNullOrEmpty(value = element.GetString()!);
    }

    private static bool HasItems(JsonElement root, string property)
        => root.TryGetProperty(property, out var value) &&
           value.ValueKind == JsonValueKind.Array && value.GetArrayLength() > 0;
}
