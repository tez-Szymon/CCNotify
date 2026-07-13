using CCNotify.Core;

namespace CCNotify.Windows;

internal sealed class ClaudeProviderAdapter : IProviderAdapter
{
    public ProviderDescriptor Descriptor { get; } = new(
        "claude",
        "Claude Code",
        new HashSet<ProviderCapability>([
            ProviderCapability.NeedsAction, ProviderCapability.Completion,
            ProviderCapability.Failure, ProviderCapability.Status]),
        ProviderCapabilityLevel.Rich);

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
        return ClaudeEventNormalizer.Normalize(payload, context.Target, context.Source);
    }

    private void AtomicWrite(string contents)
    {
        var temporary = SettingsPath + ".tmp";
        File.WriteAllText(temporary, contents);
        File.Move(temporary, SettingsPath, true);
    }
}
