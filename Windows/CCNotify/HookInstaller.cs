using CCNotify.Core;

namespace CCNotify.Windows;

internal sealed class HookInstaller
{
    internal string SettingsPath => Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".claude", "settings.json");

    internal bool IsInstalled() => File.Exists(SettingsPath) && HookSettings.IsInstalled(File.ReadAllText(SettingsPath));

    internal void Install(string executablePath)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(SettingsPath)!);
        var existing = File.Exists(SettingsPath) ? File.ReadAllText(SettingsPath) : null;
        var backup = SettingsPath + ".ccnotify-backup";
        if (existing is not null && !File.Exists(backup)) File.WriteAllText(backup, existing);
        AtomicWrite(HookSettings.Install(existing, executablePath));
    }

    internal void Uninstall()
    {
        var existing = File.Exists(SettingsPath) ? File.ReadAllText(SettingsPath) : null;
        AtomicWrite(HookSettings.Uninstall(existing));
    }

    private void AtomicWrite(string contents)
    {
        var temporary = SettingsPath + ".tmp";
        File.WriteAllText(temporary, contents);
        File.Move(temporary, SettingsPath, true);
    }
}
