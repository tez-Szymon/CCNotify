using System.Text.Json;
using System.Text.Json.Nodes;
using CCNotify.Core;

var tests = new (string Name, Action Run)[]
{
    ("decodes shared AgentEvent fixtures", DecodeSharedAgentEventFixtures),
    ("round-trips AgentEvent wire values", RoundTripAgentEvent),
    ("normalizes Claude lifecycle fixtures", NormalizeClaudeFixtures),
    ("normalizes OpenCode fixtures", NormalizeOpenCodeFixtures),
    ("generates privacy-safe OpenCode plugin", GenerateOpenCodePlugin),
    ("normalizes Gemini fixtures", NormalizeGeminiFixtures),
    ("installs Gemini hooks idempotently", InstallGeminiHooks),
    ("uninstalls only managed Gemini hooks", UninstallGeminiHooks),
    ("normalizes Codex completion", NormalizeCodexCompletion),
    ("round-trips existing Codex notify", RoundTripCodexNotify),
    ("keeps profile Codex notify untouched", PreserveProfileCodexNotify),
    ("forwards existing WSL Codex notify", ForwardWslCodexNotify),
    ("generates provider-neutral WSL bridge", GenerateWslBridge),
    ("parses hook payload", ParseHookPayload),
    ("marks WSL events", ParseWslFlag),
    ("installs without replacing settings", InstallPreservesSettings),
    ("install is idempotent", InstallIsIdempotent),
    ("uninstall preserves other hooks", UninstallPreservesOtherHooks),
    ("installs direct WSL hook", InstallWslHook),
    ("WSL repair updates executable path", WslRepairUpdatesPath)
};

foreach (var test in tests)
{
    test.Run();
    Console.WriteLine($"PASS {test.Name}");
}

static void DecodeSharedAgentEventFixtures()
{
    var fixtureDirectory = Path.Combine(FindRepositoryRoot(), "docs", "fixtures", "normalized");
    var expectedProviders = new HashSet<string>(["claude", "opencode", "gemini", "codex"]);
    foreach (var path in Directory.GetFiles(fixtureDirectory, "*.json"))
    {
        var agentEvent = AgentEventJson.Deserialize(File.ReadAllText(path));
        Assert(agentEvent is not null, $"{Path.GetFileName(path)} should decode");
        Assert(agentEvent!.SchemaVersion == 1, "schema version should match");
        Assert(expectedProviders.Remove(agentEvent.Provider), "provider should be represented once");
        Assert(AgentEventJson.Deserialize(AgentEventJson.Serialize(agentEvent)) == agentEvent,
            "fixture should survive a JSON round trip");
    }
    Assert(expectedProviders.Count == 0, "all provider fixtures should be covered");
}

static void RoundTripAgentEvent()
{
    var agentEvent = AgentEvent.Create(
        "future-cli", AgentEventType.NeedsAction, "session", @"C:\work\demo",
        "Future CLI needs input.", new AgentEventSource(AgentEnvironment.Windows),
        new AgentEventTarget("windows-terminal", null, "42", RoutingConfidence.Window));
    var json = AgentEventJson.Serialize(agentEvent);
    Assert(json.Contains("\"eventType\":\"needs_action\"", StringComparison.Ordinal),
        "event type should use the v1 wire value");
    Assert(AgentEventJson.Deserialize(json) == agentEvent, "event should round trip");
    Assert(agentEvent.ProviderDisplayName == "future-cli", "provider identifiers should be open-ended");
}

static void NormalizeClaudeFixtures()
{
    var directory = Path.Combine(FindRepositoryRoot(), "docs", "fixtures", "providers", "claude");
    var expected = new Dictionary<string, AgentEventType>
    {
        ["permission-request.json"] = AgentEventType.NeedsAction,
        ["stop.json"] = AgentEventType.Completed,
        ["stop-failure.json"] = AgentEventType.Failed
    };
    foreach (var item in expected)
    {
        var agentEvent = ClaudeEventNormalizer.Normalize(
            File.ReadAllText(Path.Combine(directory, item.Key)),
            new AgentEventTarget(null, null, "42", RoutingConfidence.Window),
            new AgentEventSource(AgentEnvironment.Windows));
        Assert(agentEvent?.EventType == item.Value, $"{item.Key} should normalize to {item.Value}");
        Assert(!agentEvent!.Message.Contains("Sensitive", StringComparison.Ordinal),
            "content-bearing fields must not be forwarded");
    }
}

static void NormalizeOpenCodeFixtures()
{
    var directory = Path.Combine(FindRepositoryRoot(), "docs", "fixtures", "providers", "opencode");
    var expected = new Dictionary<string, AgentEventType>
    {
        ["permission-asked.json"] = AgentEventType.NeedsAction,
        ["session-idle.json"] = AgentEventType.Completed,
        ["session-error.json"] = AgentEventType.Failed
    };
    foreach (var item in expected)
    {
        var agentEvent = OpenCodeEventNormalizer.Normalize(
            File.ReadAllText(Path.Combine(directory, item.Key)),
            new AgentEventTarget(null, null, null, RoutingConfidence.None),
            new AgentEventSource(AgentEnvironment.Windows));
        Assert(agentEvent?.EventType == item.Value, $"{item.Key} should normalize to {item.Value}");
        Assert(agentEvent!.ProjectName == "shop", "project name should be normalized");
    }
}

static void GenerateOpenCodePlugin()
{
    const string executable = "C:\\Program Files\\Agent Tools\\CCNotify.exe";
    var plugin = OpenCodePlugin.Contents(executable);
    Assert(OpenCodePlugin.IsManaged(plugin), "plugin should carry an ownership marker");
    Assert(plugin.Contains("session_id", StringComparison.Ordinal), "plugin should emit the session ID");
    Assert(!plugin.Contains("tool_input", StringComparison.Ordinal), "plugin should not emit tool input");
    Assert(!plugin.Contains("properties.error", StringComparison.Ordinal), "plugin should not emit raw errors");
    var executableLine = plugin.Split('\n').First(line => line.StartsWith("const executable = ", StringComparison.Ordinal));
    var encoded = executableLine["const executable = ".Length..];
    Assert(JsonSerializer.Deserialize<string>(encoded) == executable, "Windows path should be JS-safe");
    var wslPlugin = OpenCodePlugin.Contents("/home/test user/.local/bin/ccnotify-wsl-hook");
    Assert(wslPlugin.Contains("\"--provider\", \"opencode\"", StringComparison.Ordinal),
        "WSL plugin should select OpenCode through the shared bridge");
}

static void NormalizeGeminiFixtures()
{
    var directory = Path.Combine(FindRepositoryRoot(), "docs", "fixtures", "providers", "gemini");
    var expected = new Dictionary<string, AgentEventType>
    {
        ["notification.json"] = AgentEventType.NeedsAction,
        ["after-agent.json"] = AgentEventType.Completed,
        ["session-end.json"] = AgentEventType.Status
    };
    foreach (var item in expected)
    {
        var agentEvent = GeminiEventNormalizer.Normalize(
            File.ReadAllText(Path.Combine(directory, item.Key)),
            new AgentEventTarget(null, null, null, RoutingConfidence.None),
            new AgentEventSource(AgentEnvironment.Windows));
        Assert(agentEvent?.EventType == item.Value, $"{item.Key} should normalize to {item.Value}");
        Assert(!agentEvent!.Message.Contains("Sensitive", StringComparison.Ordinal),
            "content-bearing fields must not be forwarded");
    }
}

static void InstallGeminiHooks()
{
    const string existing = """{"theme":"dark","hooks":{"AfterAgent":[{"hooks":[{"type":"command","name":"Other","command":"other"}]}]}}""";
    var first = GeminiHookSettings.Install(existing, @"C:\Program Files\CCNotify\CCNotify.exe");
    var second = GeminiHookSettings.Install(first, @"C:\Program Files\CCNotify\CCNotify.exe");
    Assert(GeminiHookSettings.IsInstalled(second), "all Gemini handlers should be installed");
    var root = JsonNode.Parse(second)!;
    Assert(root["theme"]!.GetValue<string>() == "dark", "unrelated Gemini settings should remain");
    var handlers = root["hooks"]!["AfterAgent"]!.AsArray()
        .SelectMany(group => group!["hooks"]!.AsArray())
        .Where(handler => handler!["name"]?.GetValue<string>() == "CCNotify")
        .ToArray();
    Assert(handlers.Length == 1, "repair should not duplicate Gemini handlers");
    var command = handlers[0]!["command"]!.GetValue<string>();
    Assert(command.StartsWith("\"C:\\Program Files\\CCNotify\\CCNotify.exe\"", StringComparison.Ordinal),
        "command should quote a Windows path with spaces");
    var wsl = GeminiHookSettings.InstallWsl(null, "/home/test user's tools/ccnotify-wsl-hook");
    var wslCommand = JsonNode.Parse(wsl)!["hooks"]!["Notification"]![0]!["hooks"]![0]!["command"]!.GetValue<string>();
    Assert(wslCommand.StartsWith("'/home/test user'\"'\"'s tools/ccnotify-wsl-hook'", StringComparison.Ordinal),
        "WSL command should use safe POSIX quoting");
}

static void UninstallGeminiHooks()
{
    const string existing = """{"hooks":{"SessionEnd":[{"hooks":[{"type":"command","name":"Other","command":"cleanup"}]}]}}""";
    var installed = GeminiHookSettings.Install(existing, @"C:\CCNotify.exe");
    var removed = GeminiHookSettings.Uninstall(installed);
    Assert(!GeminiHookSettings.IsInstalled(removed), "managed Gemini hooks should be removed");
    Assert(removed.Contains("cleanup", StringComparison.Ordinal), "third-party Gemini hooks should remain");
}

static void NormalizeCodexCompletion()
{
    var path = Path.Combine(FindRepositoryRoot(), "docs", "fixtures", "providers", "codex", "agent-turn-complete.json");
    var agentEvent = CodexEventNormalizer.Normalize(
        File.ReadAllText(path),
        new AgentEventTarget(null, null, "42", RoutingConfidence.Window),
        new AgentEventSource(AgentEnvironment.Windows));
    if (agentEvent is not { Provider: "codex", EventType: AgentEventType.Completed })
        throw new InvalidOperationException("Codex completion should normalize");
    Assert(!agentEvent.Message.Contains("Sensitive", StringComparison.Ordinal),
        "Codex content fields must not be forwarded");
}

static void RoundTripCodexNotify()
{
    const string original = """
    model = "gpt-5"
    notify = [
      "C:\\Program Files\\Other Notifier\\notify.exe",
      '--literal-argument', # preserve this comment
    ]

    [tui]
    notifications = ["agent-turn-complete"]
    """;
    var installed = CodexNotifySettings.Install(original, @"C:\Program Files\CCNotify\CCNotify.exe");
    Assert(CodexNotifySettings.IsInstalled(installed), "Codex notify should be installed");
    Assert(installed.Contains("--forward-notify", StringComparison.Ordinal), "existing notifier should be forwarded");
    Assert(CodexNotifySettings.Uninstall(installed) == original, "uninstall should restore exact TOML");
    var repaired = CodexNotifySettings.Install(installed, @"C:\New Path\CCNotify.exe");
    Assert(repaired.Split(CodexNotifySettings.BeginMarker).Length == 2, "repair should keep one managed block");
    Assert(repaired.Contains("C:\\\\New Path", StringComparison.Ordinal), "repair should update executable path");
}

static void PreserveProfileCodexNotify()
{
    const string original = """
    [profiles.work]
    notify = ["profile-only"]
    model = "gpt-5"
    """;
    var installed = CodexNotifySettings.Install(original, @"C:\CCNotify.exe");
    Assert(installed.Contains("notify = [\"profile-only\"]", StringComparison.Ordinal),
        "profile-scoped notify should remain untouched");
    Assert(CodexNotifySettings.Uninstall(installed) == original, "profile config should round trip");
    AssertThrows<InvalidDataException>(() => CodexNotifySettings.Install("notify = command\n", @"C:\CCNotify.exe"),
        "unsupported top-level notify should be rejected");
}

static void ForwardWslCodexNotify()
{
    const string original = "notify = [\"/home/test user's tools/notify\", \"--desktop\"]\n";
    var installed = CodexNotifySettings.InstallWsl(
        original, "/home/test user's tools/ccnotify-wsl-hook");
    Assert(CodexNotifySettings.IsInstalled(installed), "WSL Codex notify should be installed");
    Assert(installed.Contains("\"sh\", \"-c\"", StringComparison.Ordinal),
        "existing WSL notify should use a safe dispatcher");
    Assert(installed.Contains("--provider codex", StringComparison.Ordinal),
        "WSL dispatcher should select Codex");
    Assert(CodexNotifySettings.Uninstall(installed) == original,
        "WSL Codex uninstall should restore exact TOML");
    var direct = CodexNotifySettings.InstallWsl(null, "/home/test/ccnotify-wsl-hook");
    Assert(direct.Contains("\"--payload-argument\"", StringComparison.Ordinal),
        "direct WSL notify should accept Codex's appended payload");
}

static void GenerateWslBridge()
{
    var script = WslBridgeScript.Contents;
    Assert(script.Contains(WslBridgeScript.Marker, StringComparison.Ordinal), "WSL bridge should be owned");
    Assert(script.Contains("--provider \"$provider\"", StringComparison.Ordinal), "WSL bridge should route providers");
    Assert(script.Contains("--distribution \"$distribution\"", StringComparison.Ordinal), "WSL bridge should pass distribution");
    Assert(script.Contains("--linux-cwd \"$PWD\"", StringComparison.Ordinal), "WSL bridge should pass Linux cwd");
    Assert(script.Contains("--wt-session \"$WT_SESSION\"", StringComparison.Ordinal), "WSL bridge should pass terminal session");
    Assert(script.Contains("--payload-argument)", StringComparison.Ordinal), "WSL bridge should accept Codex argument payloads");
    Assert(script.Contains(">/dev/null 2>&1 || true", StringComparison.Ordinal), "WSL bridge should fail open silently");
    Assert(script.Contains("[ \"$provider\" = \"gemini\" ]", StringComparison.Ordinal) &&
           script.Contains("printf '{}\\n'", StringComparison.Ordinal), "WSL bridge should answer Gemini with JSON");
}

static string FindRepositoryRoot()
{
    var directory = new DirectoryInfo(AppContext.BaseDirectory);
    while (directory is not null)
    {
        if (File.Exists(Path.Combine(directory.FullName, "docs", "event-schema-v1.json")))
            return directory.FullName;
        directory = directory.Parent;
    }
    throw new DirectoryNotFoundException("Could not locate the CCNotify repository root.");
}

static void ParseHookPayload()
{
    var hookEvent = HookEvent.FromHookPayload("""{"session_id":"abc","cwd":"C:\\work\\demo","notification_type":"permission_prompt"}""", 42);
    Assert(hookEvent is not null, "event should parse");
    Assert(hookEvent!.SessionId == "abc", "session ID should match");
    Assert(hookEvent.ProjectName == "demo", "project should use the final path component");
    Assert(hookEvent.TargetWindow == 42, "window handle should be retained");
}

static void ParseWslFlag()
{
    var native = HookEvent.FromHookPayload("""{"session_id":"a","cwd":"C:\\x"}""", 1);
    Assert(native is { FromWsl: false }, "events default to not-from-WSL");
    var wsl = HookEvent.FromHookPayload("""{"session_id":"a","cwd":"/home/u/x"}""", 1, fromWsl: true);
    Assert(wsl is { FromWsl: true }, "fromWsl flag should be retained");
}

static void InstallPreservesSettings()
{
    const string existing = """{"theme":"dark","hooks":{"Notification":[{"matcher":"custom","hooks":[{"type":"command","command":"other.exe"}]}]}}""";
    var installed = HookSettings.Install(existing, @"C:\Apps\CCNotify.exe");
    var root = JsonNode.Parse(installed)!.AsObject();
    Assert(root["theme"]!.GetValue<string>() == "dark", "unrelated settings should remain");
    Assert(HookSettings.IsInstalled(installed), "both CCNotify handlers should be present");
    Assert(root["hooks"]!["Notification"]!.AsArray().Count == 4, "existing hook group should remain");
    Assert(root["hooks"]!["PermissionRequest"] is not null, "permission lifecycle hook should be installed");
    Assert(root["hooks"]!["Stop"] is not null, "completion lifecycle hook should be installed");
    Assert(root["hooks"]!["StopFailure"] is not null, "failure lifecycle hook should be installed");
}

static void InstallIsIdempotent()
{
    var once = HookSettings.Install(null, @"C:\Apps\CCNotify.exe");
    var twice = HookSettings.Install(once, @"C:\Apps\CCNotify.exe");
    var groups = JsonNode.Parse(twice)!["hooks"]!["Notification"]!.AsArray();
    Assert(groups.Count == 3, "repair should not duplicate groups");
    Assert(groups.All(group => group!["hooks"]!.AsArray().Count == 1), "repair should not duplicate handlers");
}

static void UninstallPreservesOtherHooks()
{
    const string existing = """{"hooks":{"Notification":[{"matcher":"permission_prompt","hooks":[{"type":"command","command":"other.exe"}]}]}}""";
    var installed = HookSettings.Install(existing, @"C:\Apps\CCNotify.exe");
    var removed = HookSettings.Uninstall(installed);
    Assert(!HookSettings.IsInstalled(removed), "CCNotify handlers should be removed");
    Assert(removed.Contains("other.exe", StringComparison.Ordinal), "unrelated handler should remain");
}

static void InstallWslHook()
{
    var installed = HookSettings.InstallWsl(null, "/mnt/c/Program Files/CCNotify/CCNotify.exe");
    var root = JsonNode.Parse(installed)!;
    Assert(HookSettings.IsWslInstalled(installed), "rich WSL handlers should be present");
    var handler = root["hooks"]!["Notification"]![0]!["hooks"]![0]!;
    Assert(handler["command"]!.GetValue<string>().EndsWith("CCNotify.exe"), "WSL hook should call the shared bridge");
    Assert(handler["args"]!.AsArray().Any(value => value!.GetValue<string>() == "claude"), "WSL hook should select Claude");
    Assert(root["hooks"]!["PermissionRequest"] is not null, "WSL should install permission lifecycle hooks");
    Assert(root["hooks"]!["StopFailure"] is not null, "WSL should install failure lifecycle hooks");
    Assert(!HookSettings.IsWslInstalled(HookSettings.UninstallWsl(installed)), "WSL uninstall should remove its handlers");
}

static void WslRepairUpdatesPath()
{
    var old = HookSettings.InstallWsl(null, "/mnt/c/old/CCNotify.exe");
    var repaired = HookSettings.InstallWsl(old, "/mnt/c/new/CCNotify.exe");
    Assert(!repaired.Contains("/mnt/c/old", StringComparison.Ordinal), "repair should remove the stale path");
    Assert(repaired.Contains("/mnt/c/new", StringComparison.Ordinal), "repair should store the current path");
}

static void Assert(bool condition, string message)
{
    if (!condition) throw new InvalidOperationException(message);
}

static void AssertThrows<T>(Action action, string message) where T : Exception
{
    try { action(); }
    catch (T) { return; }
    throw new InvalidOperationException(message);
}
