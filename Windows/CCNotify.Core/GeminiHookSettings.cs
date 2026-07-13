using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.Json.Serialization.Metadata;

namespace CCNotify.Core;

public static class GeminiHookSettings
{
    public const string Marker = "ccnotify";
    private static readonly string[] ManagedEvents = ["Notification", "AfterAgent", "SessionEnd"];

    public static string Install(string? json, string executablePath)
        => InstallCommand(json, $"\"{executablePath}\" --hook --provider gemini --source {Marker}");

    public static string InstallWsl(string? json, string bridgePath)
        => InstallCommand(json, $"{PosixQuote(bridgePath)} --provider gemini --source {Marker}");

    private static string InstallCommand(string? json, string command)
    {
        var root = ParseRoot(json);
        var hooks = root["hooks"] as JsonObject ?? new JsonObject();
        root["hooks"] = hooks;
        RemoveOurs(hooks);
        var handler = CreateHandler(command);

        var notifications = hooks["Notification"] as JsonArray ?? new JsonArray();
        hooks["Notification"] = notifications;
        notifications.Add(new JsonObject
        {
            ["matcher"] = "ToolPermission",
            ["hooks"] = new JsonArray(handler.DeepClone())
        });
        foreach (var name in new[] { "AfterAgent", "SessionEnd" })
        {
            var groups = hooks[name] as JsonArray ?? new JsonArray();
            hooks[name] = groups;
            groups.Add(new JsonObject { ["hooks"] = new JsonArray(handler.DeepClone()) });
        }
        return root.ToJsonString(JsonOptions);
    }

    public static string Uninstall(string? json)
    {
        var root = ParseRoot(json);
        if (root["hooks"] is not JsonObject hooks) return root.ToJsonString(JsonOptions);
        RemoveOurs(hooks);
        if (hooks.Count == 0) root.Remove("hooks");
        return root.ToJsonString(JsonOptions);
    }

    public static bool IsInstalled(string? json)
    {
        JsonObject root;
        try { root = ParseRoot(json); }
        catch (Exception error) when (error is JsonException or InvalidDataException) { return false; }
        if (root["hooks"] is not JsonObject hooks) return false;
        return ManagedEvents.All(name => hooks[name] is JsonArray groups && groups
            .OfType<JsonObject>()
            .Any(group => (name != "Notification" || group["matcher"]?.GetValue<string>() == "ToolPermission") &&
                          ContainsOurs(group)));
    }

    private static void RemoveOurs(JsonObject hooks)
    {
        foreach (var name in ManagedEvents)
        {
            if (hooks[name] is not JsonArray groups) continue;
            foreach (var group in groups.OfType<JsonObject>().ToList())
            {
                if (group["hooks"] is not JsonArray handlers) continue;
                foreach (var handler in handlers.OfType<JsonObject>().Where(IsOurs).ToList()) handlers.Remove(handler);
                if (handlers.Count == 0) groups.Remove(group);
            }
            if (groups.Count == 0) hooks.Remove(name);
        }
    }

    private static JsonObject ParseRoot(string? json)
    {
        if (string.IsNullOrWhiteSpace(json)) return new JsonObject();
        return JsonNode.Parse(json) as JsonObject
               ?? throw new InvalidDataException("Gemini CLI settings must contain a JSON object.");
    }

    private static JsonObject CreateHandler(string command) => new()
    {
        ["type"] = "command",
        ["name"] = "CCNotify",
        ["command"] = command,
        ["description"] = "Send a privacy-safe local attention event to CCNotify",
        ["timeout"] = 1000
    };

    private static bool ContainsOurs(JsonObject group)
        => group["hooks"] is JsonArray handlers && handlers.OfType<JsonObject>().Any(IsOurs);

    private static bool IsOurs(JsonObject handler)
        => handler["name"]?.GetValue<string>() == "CCNotify" &&
           handler["command"]?.GetValue<string>() is { } command &&
           command.Contains("--provider gemini", StringComparison.Ordinal) &&
           command.Contains($"--source {Marker}", StringComparison.Ordinal);

    private static string PosixQuote(string value)
        => "'" + value.Replace("'", "'\"'\"'", StringComparison.Ordinal) + "'";

    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        WriteIndented = true,
        TypeInfoResolver = new DefaultJsonTypeInfoResolver()
    };
}
