using CCNotify.Core;

namespace CCNotify.Windows;

internal sealed class CodexProviderAdapter : IProviderAdapter
{
    public ProviderDescriptor Descriptor { get; } = new(
        "codex",
        "Codex",
        new HashSet<ProviderCapability>([ProviderCapability.Completion]),
        ProviderCapabilityLevel.CompletionOnly);

    internal string SettingsPath => Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".codex", "config.toml");

    public bool IsInstalled()
        => File.Exists(SettingsPath) && CodexNotifySettings.IsInstalled(File.ReadAllText(SettingsPath));

    public void Install(string executablePath)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(SettingsPath)!);
        var existing = File.Exists(SettingsPath) ? File.ReadAllText(SettingsPath) : null;
        var backup = SettingsPath + ".ccnotify-backup";
        if (existing is not null && !File.Exists(backup)) File.WriteAllText(backup, existing);
        AtomicWrite(CodexNotifySettings.Install(existing, executablePath));
    }

    public void Uninstall()
    {
        if (!File.Exists(SettingsPath)) return;
        AtomicWrite(CodexNotifySettings.Uninstall(File.ReadAllText(SettingsPath)));
    }

    public AgentEvent? Normalize(string payload, ProviderEventContext context)
        => CodexEventNormalizer.Normalize(payload, context.Target, context.Source);

    private void AtomicWrite(string contents)
    {
        var temporary = SettingsPath + ".tmp";
        File.WriteAllText(temporary, contents);
        File.Move(temporary, SettingsPath, true);
    }
}
