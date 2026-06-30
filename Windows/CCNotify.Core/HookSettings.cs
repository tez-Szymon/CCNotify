using System.Text.Json;
using System.Text.Json.Nodes;

namespace CCNotify.Core;

public static class HookSettings
{
    public const string Marker = "ccnotify-windows";
    private static readonly string[] Matchers = ["permission_prompt", "idle_prompt"];

    public static bool IsInstalled(string? json)
    {
        var root = ParseRoot(json, throwOnInvalid: false);
        var groups = root?["hooks"]?["Notification"] as JsonArray;
        return groups is not null && Matchers.All(matcher => groups
            .OfType<JsonObject>()
            .Any(group => group["matcher"]?.GetValue<string>() == matcher &&
                          (group["hooks"] as JsonArray)?.OfType<JsonObject>().Any(IsOurs) == true));
    }

    public static string Install(string? json, string executablePath)
    {
        var root = ParseRoot(json, throwOnInvalid: true)!;
        var hooks = root["hooks"] as JsonObject ?? new JsonObject();
        root["hooks"] = hooks;
        var groups = hooks["Notification"] as JsonArray ?? new JsonArray();
        hooks["Notification"] = groups;

        foreach (var matcher in Matchers)
        {
            var group = groups.OfType<JsonObject>()
                .FirstOrDefault(item => item["matcher"]?.GetValue<string>() == matcher);
            if (group is null)
            {
                group = new JsonObject { ["matcher"] = matcher, ["hooks"] = new JsonArray() };
                groups.Add(group);
            }

            var handlers = group["hooks"] as JsonArray ?? new JsonArray();
            group["hooks"] = handlers;
            if (!handlers.OfType<JsonObject>().Any(IsOurs)) handlers.Add(CreateHandler(executablePath));
        }

        return root.ToJsonString(JsonOptions);
    }

    public static string Uninstall(string? json)
    {
        var root = ParseRoot(json, throwOnInvalid: true)!;
        if (root["hooks"] is not JsonObject hooks || hooks["Notification"] is not JsonArray groups)
            return root.ToJsonString(JsonOptions);

        foreach (var group in groups.OfType<JsonObject>().ToList())
        {
            if (group["hooks"] is not JsonArray handlers) continue;
            foreach (var handler in handlers.OfType<JsonObject>().Where(IsOurs).ToList()) handlers.Remove(handler);
            if (handlers.Count == 0) groups.Remove(group);
        }
        if (groups.Count == 0) hooks.Remove("Notification");
        if (hooks.Count == 0) root.Remove("hooks");
        return root.ToJsonString(JsonOptions);
    }

    private static JsonObject? ParseRoot(string? json, bool throwOnInvalid)
    {
        if (string.IsNullOrWhiteSpace(json)) return new JsonObject();
        try
        {
            return JsonNode.Parse(json) as JsonObject ??
                   (throwOnInvalid ? throw new InvalidDataException("Claude Code settings must contain a JSON object.") : null);
        }
        catch (JsonException) when (!throwOnInvalid)
        {
            return null;
        }
    }

    private static JsonObject CreateHandler(string executablePath) => new()
    {
        ["type"] = "command",
        ["command"] = executablePath,
        ["args"] = new JsonArray("--hook", "--source", Marker),
        ["timeout"] = 5
    };

    private static bool IsOurs(JsonObject handler) =>
        handler["args"] is JsonArray args && args.Any(value => value?.GetValue<string>() == Marker);

    private static readonly JsonSerializerOptions JsonOptions = new() { WriteIndented = true };
}
