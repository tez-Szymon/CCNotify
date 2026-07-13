using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.Json.Serialization.Metadata;

namespace CCNotify.Core;

public static class HookSettings
{
    public const string Marker = "ccnotify-windows";
    public const string WslMarker = "ccnotify-wsl";
    private static readonly string[] NotificationMatchers =
        ["elicitation_dialog", "agent_needs_input", "agent_completed"];
    private static readonly string[] LifecycleEvents = ["PermissionRequest", "Stop", "StopFailure"];
    private static readonly string[] NativeEvents = ["Notification", .. LifecycleEvents];

    public static bool IsInstalled(string? json)
    {
        var root = ParseRoot(json, throwOnInvalid: false);
        var hooks = root?["hooks"] as JsonObject;
        if (hooks is null) return false;
        var notifications = hooks["Notification"] as JsonArray;
        if (notifications is null || !NotificationMatchers.All(matcher => notifications
                .OfType<JsonObject>()
                .Any(group => group["matcher"]?.GetValue<string>() == matcher && ContainsOurs(group, Marker))))
            return false;
        return LifecycleEvents.All(name => hooks[name] is JsonArray groups &&
            groups.OfType<JsonObject>().Any(group => ContainsOurs(group, Marker)));
    }

    public static bool IsWslInstalled(string? json)
    {
        var root = ParseRoot(json, throwOnInvalid: false);
        var hooks = root?["hooks"] as JsonObject;
        if (hooks is null) return false;
        var notifications = hooks["Notification"] as JsonArray;
        if (notifications is null || !NotificationMatchers.All(matcher => notifications
                .OfType<JsonObject>()
                .Any(group => group["matcher"]?.GetValue<string>() == matcher && ContainsOurs(group, WslMarker))))
            return false;
        return LifecycleEvents.All(name => hooks[name] is JsonArray groups &&
            groups.OfType<JsonObject>().Any(group => ContainsOurs(group, WslMarker)));
    }

    public static string Install(string? json, string executablePath)
    {
        var root = ParseRoot(json, throwOnInvalid: true)!;
        var hooks = root["hooks"] as JsonObject ?? new JsonObject();
        root["hooks"] = hooks;
        RemoveOurs(hooks, NativeEvents, Marker);

        var notifications = hooks["Notification"] as JsonArray ?? new JsonArray();
        hooks["Notification"] = notifications;
        foreach (var matcher in NotificationMatchers)
            notifications.Add(new JsonObject
            {
                ["matcher"] = matcher,
                ["hooks"] = new JsonArray(CreateHandler(executablePath, Marker, false, "claude"))
            });
        foreach (var name in LifecycleEvents)
        {
            var groups = hooks[name] as JsonArray ?? new JsonArray();
            hooks[name] = groups;
            groups.Add(new JsonObject
            {
                ["hooks"] = new JsonArray(CreateHandler(executablePath, Marker, false, "claude"))
            });
        }
        return root.ToJsonString(JsonOptions);
    }

    public static string InstallWsl(string? json, string executablePath)
    {
        var root = ParseRoot(json, throwOnInvalid: true)!;
        var hooks = root["hooks"] as JsonObject ?? new JsonObject();
        root["hooks"] = hooks;
        RemoveOurs(hooks, NativeEvents, WslMarker);

        var notifications = hooks["Notification"] as JsonArray ?? new JsonArray();
        hooks["Notification"] = notifications;
        foreach (var matcher in NotificationMatchers)
            notifications.Add(new JsonObject
            {
                ["matcher"] = matcher,
                ["hooks"] = new JsonArray(CreateHandler(executablePath, WslMarker, false, "claude"))
            });
        foreach (var name in LifecycleEvents)
        {
            var groups = hooks[name] as JsonArray ?? new JsonArray();
            hooks[name] = groups;
            groups.Add(new JsonObject
            {
                ["hooks"] = new JsonArray(CreateHandler(executablePath, WslMarker, false, "claude"))
            });
        }
        return root.ToJsonString(JsonOptions);
    }

    public static string Uninstall(string? json)
        => Uninstall(json, NativeEvents, Marker);

    public static string UninstallWsl(string? json)
        => Uninstall(json, NativeEvents, WslMarker);

    private static string Uninstall(string? json, IReadOnlyList<string> events, string marker)
    {
        var root = ParseRoot(json, throwOnInvalid: true)!;
        if (root["hooks"] is not JsonObject hooks) return root.ToJsonString(JsonOptions);
        RemoveOurs(hooks, events, marker);
        if (hooks.Count == 0) root.Remove("hooks");
        return root.ToJsonString(JsonOptions);
    }

    private static void RemoveOurs(JsonObject hooks, IReadOnlyList<string> events, string marker)
    {
        foreach (var name in events)
        {
            if (hooks[name] is not JsonArray groups) continue;
            foreach (var group in groups.OfType<JsonObject>().ToList())
            {
                if (group["hooks"] is not JsonArray handlers) continue;
                foreach (var handler in handlers.OfType<JsonObject>().Where(item => IsOurs(item, marker)).ToList())
                    handlers.Remove(handler);
                if (handlers.Count == 0) groups.Remove(group);
            }
            if (groups.Count == 0) hooks.Remove(name);
        }
    }

    private static JsonObject? ParseRoot(string? json, bool throwOnInvalid)
    {
        if (string.IsNullOrWhiteSpace(json)) return new JsonObject();
        try
        {
            return JsonNode.Parse(json) as JsonObject ??
                   (throwOnInvalid ? throw new InvalidDataException("Claude Code settings must contain a JSON object.") : null);
        }
        catch (JsonException) when (!throwOnInvalid) { return null; }
    }

    private static JsonObject CreateHandler(string executablePath, string marker, bool fromWsl, string? provider)
    {
        var args = new JsonArray("--hook");
        if (provider is not null)
        {
            args.Add("--provider");
            args.Add(provider);
        }
        if (fromWsl) args.Add("--from-wsl");
        args.Add("--source");
        args.Add(marker);
        return new JsonObject
        {
            ["type"] = "command",
            ["command"] = executablePath,
            ["args"] = args,
            ["timeout"] = 5
        };
    }

    private static bool ContainsOurs(JsonObject group, string marker)
        => group["hooks"] is JsonArray handlers && handlers.OfType<JsonObject>().Any(item => IsOurs(item, marker));

    private static bool IsOurs(JsonObject handler, string marker)
        => handler["args"] is JsonArray args && args.Any(value => value?.GetValue<string>() == marker);

    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        WriteIndented = true,
        TypeInfoResolver = new DefaultJsonTypeInfoResolver()
    };
}
