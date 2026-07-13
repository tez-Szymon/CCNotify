using CCNotify.Core;

namespace CCNotify.Windows;

internal sealed class ClaudeProviderAdapter : IProviderAdapter
{
    public ProviderDescriptor Descriptor { get; } = new(
        "claude",
        "Claude Code",
        new HashSet<ProviderCapability>([ProviderCapability.NeedsAction, ProviderCapability.Completion]),
        ProviderCapabilityLevel.ActionAndCompletion);

    internal string SettingsPath => Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".claude", "settings.json");

    public bool IsInstalled() => File.Exists(SettingsPath) && HookSettings.IsInstalled(File.ReadAllText(SettingsPath));

    public void Install(string executablePath)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(SettingsPath)!);
        var existing = File.Exists(SettingsPath) ? File.ReadAllText(SettingsPath) : null;
        var backup = SettingsPath + ".ccnotify-backup";
        if (existing is not null && !File.Exists(backup)) File.WriteAllText(backup, existing);
        AtomicWrite(HookSettings.Install(existing, executablePath));
    }

    public void Uninstall()
    {
        var existing = File.Exists(SettingsPath) ? File.ReadAllText(SettingsPath) : null;
        AtomicWrite(HookSettings.Uninstall(existing));
    }

    public AgentEvent? Normalize(string payload, ProviderEventContext context)
    {
        var legacy = HookEvent.FromHookPayload(payload, context.TargetWindow,
            context.Source.Environment == AgentEnvironment.Wsl);
        if (legacy is null) return null;
        var type = legacy.NotificationType == "permission_prompt"
            ? AgentEventType.NeedsAction
            : AgentEventType.Completed;
        var message = type == AgentEventType.NeedsAction
            ? "Claude Code needs permission to continue."
            : "Claude Code finished and is ready for your next prompt.";
        return AgentEvent.Create(
            "claude", type, legacy.SessionId, legacy.WorkingDirectory, message,
            context.Source, context.Target, legacy.Id, legacy.ReceivedAt);
    }

    private void AtomicWrite(string contents)
    {
        var temporary = SettingsPath + ".tmp";
        File.WriteAllText(temporary, contents);
        File.Move(temporary, SettingsPath, true);
    }
}
