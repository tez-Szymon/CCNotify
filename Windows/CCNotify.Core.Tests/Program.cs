using System.Text.Json.Nodes;
using CCNotify.Core;

var tests = new (string Name, Action Run)[]
{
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
    Assert(root["hooks"]!["Notification"]!.AsArray().Count == 3, "existing hook group should remain");
}

static void InstallIsIdempotent()
{
    var once = HookSettings.Install(null, @"C:\Apps\CCNotify.exe");
    var twice = HookSettings.Install(once, @"C:\Apps\CCNotify.exe");
    var groups = JsonNode.Parse(twice)!["hooks"]!["Notification"]!.AsArray();
    Assert(groups.Count == 2, "repair should not duplicate groups");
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
    Assert(HookSettings.IsWslInstalled(installed), "both WSL handlers should be present");
    var handler = root["hooks"]!["Notification"]![0]!["hooks"]![0]!;
    Assert(handler["command"]!.GetValue<string>().EndsWith("CCNotify.exe"), "WSL hook should call the Windows executable directly");
    Assert(handler["args"]!.AsArray().Any(value => value!.GetValue<string>() == "--from-wsl"), "WSL hook should mark forwarded events");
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
