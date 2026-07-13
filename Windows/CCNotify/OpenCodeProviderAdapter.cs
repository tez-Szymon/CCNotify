using System.Text;
using CCNotify.Core;

namespace CCNotify.Windows;

internal sealed class OpenCodeProviderAdapter : IProviderAdapter
{
    public ProviderDescriptor Descriptor { get; } = new(
        "opencode",
        "OpenCode",
        new HashSet<ProviderCapability>([
            ProviderCapability.NeedsAction, ProviderCapability.Completion,
            ProviderCapability.Failure, ProviderCapability.Status]),
        ProviderCapabilityLevel.Rich);

    internal string PluginPath
    {
        get
        {
            var configured = Environment.GetEnvironmentVariable("XDG_CONFIG_HOME");
            var root = !string.IsNullOrWhiteSpace(configured) && Path.IsPathRooted(configured)
                ? configured
                : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".config");
            return Path.Combine(root, "opencode", "plugins", "ccnotify.js");
        }
    }

    public bool IsInstalled() => File.Exists(PluginPath) && OpenCodePlugin.IsManaged(File.ReadAllText(PluginPath));

    public void Install(string executablePath)
    {
        var existing = File.Exists(PluginPath) ? File.ReadAllText(PluginPath) : null;
        if (existing is not null && !OpenCodePlugin.IsManaged(existing))
            throw new InvalidOperationException(
                "The OpenCode plugin path is occupied by a file not managed by CCNotify.");
        Directory.CreateDirectory(Path.GetDirectoryName(PluginPath)!);
        AtomicWrite(OpenCodePlugin.Contents(executablePath));
    }

    public void Uninstall()
    {
        if (IsInstalled()) File.Delete(PluginPath);
    }

    public AgentEvent? Normalize(string payload, ProviderEventContext context)
        => OpenCodeEventNormalizer.Normalize(payload, context.Target, context.Source);

    private void AtomicWrite(string contents)
    {
        var temporary = PluginPath + ".tmp";
        File.WriteAllText(temporary, contents, new UTF8Encoding(false));
        File.Move(temporary, PluginPath, true);
    }
}
