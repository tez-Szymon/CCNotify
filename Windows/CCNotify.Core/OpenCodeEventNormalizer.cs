using System.Text.Json;

namespace CCNotify.Core;

public static class OpenCodeEventNormalizer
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
            if (!String(root, "event_type", out var nativeType) ||
                !String(root, "session_id", out var sessionId) ||
                !String(root, "cwd", out var projectPath)) return null;
            var classification = nativeType switch
            {
                "permission.asked" or "permission.updated"
                    => (AgentEventType.NeedsAction, "OpenCode needs permission to continue."),
                "session.idle"
                    => (AgentEventType.Completed, "OpenCode finished and is ready for your next prompt."),
                "session.error"
                    => (AgentEventType.Failed, "OpenCode could not complete the session."),
                "session.status"
                    => (AgentEventType.Status, "OpenCode session status changed."),
                _ => ((AgentEventType Type, string Message)?)null
            };
            if (classification is null) return null;
            var occurredAt = String(root, "occurred_at", out var timestamp) &&
                             DateTimeOffset.TryParse(timestamp, out var parsed)
                ? parsed
                : fallbackDate;
            return AgentEvent.Create(
                "opencode", classification.Value.Type, sessionId, projectPath,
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

public static class OpenCodePlugin
{
    public const string Marker = "ccnotify:managed-opencode-plugin:v1";

    public static string Contents(string executablePath)
    {
        var encodedPath = JsonSerializer.Serialize(executablePath);
        return $$"""
        // {{Marker}}
        const executable = {{encodedPath}}
        const supportedEvents = new Set([
          "permission.asked",
          "permission.updated",
          "session.idle",
          "session.error",
          "session.status",
        ])

        export const CCNotifyPlugin = async ({ directory, project }) => ({
          event: async ({ event }) => {
            if (!supportedEvents.has(event.type)) return
            const properties = event.properties ?? {}
            const sessionID = properties.sessionID
              ?? properties.sessionId
              ?? properties.info?.id
              ?? project?.id
              ?? `opencode:${directory}`
            const statusType = typeof properties.status === "string"
              ? properties.status
              : properties.status?.type
            const payload = JSON.stringify({
              event_type: event.type,
              session_id: String(sessionID),
              cwd: directory,
              occurred_at: new Date().toISOString(),
              status_type: statusType,
            })

            try {
              const child = Bun.spawn(
                [executable, "--hook", "--provider", "opencode"],
                { stdin: "pipe", stdout: "ignore", stderr: "ignore" },
              )
              child.stdin.write(payload)
              child.stdin.end()
              await Promise.race([
                child.exited,
                new Promise((resolve) => setTimeout(resolve, 250)),
              ])
            } catch {
              // Notification delivery must never affect OpenCode.
            }
          },
        })
        """;
    }

    public static bool IsManaged(string? contents)
        => contents?.Contains(Marker, StringComparison.Ordinal) == true;
}
