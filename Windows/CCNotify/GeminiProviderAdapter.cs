using CCNotify.Core;

namespace CCNotify.Windows;

internal sealed class GeminiProviderAdapter : IProviderAdapter
{
    public ProviderDescriptor Descriptor { get; } = new(
        "gemini",
        "Gemini CLI",
        new HashSet<ProviderCapability>([
            ProviderCapability.NeedsAction, ProviderCapability.Completion, ProviderCapability.Status]),
        ProviderCapabilityLevel.ActionAndCompletion);

    internal string SettingsPath => Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".gemini", "settings.json");

    public bool IsInstalled()
        => File.Exists(SettingsPath) && GeminiHookSettings.IsInstalled(File.ReadAllText(SettingsPath));

    public void Install(string executablePath)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(SettingsPath)!);
        var existing = File.Exists(SettingsPath) ? File.ReadAllText(SettingsPath) : null;
        var backup = SettingsPath + ".ccnotify-backup";
        if (existing is not null && !File.Exists(backup)) File.WriteAllText(backup, existing);
        AtomicWrite(GeminiHookSettings.Install(existing, executablePath));
    }

    public void Uninstall()
    {
        var existing = File.Exists(SettingsPath) ? File.ReadAllText(SettingsPath) : null;
        AtomicWrite(GeminiHookSettings.Uninstall(existing));
    }

    public AgentEvent? Normalize(string payload, ProviderEventContext context)
        => GeminiEventNormalizer.Normalize(payload, context.Target, context.Source);

    private void AtomicWrite(string contents)
    {
        var temporary = SettingsPath + ".tmp";
        File.WriteAllText(temporary, contents);
        File.Move(temporary, SettingsPath, true);
    }
}
