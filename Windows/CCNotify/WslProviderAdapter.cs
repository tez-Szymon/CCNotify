using CCNotify.Core;

namespace CCNotify.Windows;

internal sealed record WslBridgeContext(string CommandPath, string Distribution);

internal interface IWslProviderAdapter
{
    string Id { get; }
    string DisplayName { get; }
    string DetectionScript { get; }
    string ReadConfigurationScript { get; }
    string WriteConfigurationScript { get; }
    bool IsInstalled(string? configuration);
    string Install(string? configuration, WslBridgeContext bridge);
    string Uninstall(string configuration);
}

internal sealed class WslProviderRegistry
{
    private readonly IReadOnlyList<IWslProviderAdapter> adapters;

    internal WslProviderRegistry(IEnumerable<IWslProviderAdapter> adapters)
        => this.adapters = adapters.ToArray();

    internal static WslProviderRegistry Default() => new([
        new WslClaudeProviderAdapter(),
        new WslOpenCodeProviderAdapter(),
        new WslGeminiProviderAdapter(),
        new WslCodexProviderAdapter()
    ]);

    internal IReadOnlyList<IWslProviderAdapter> Adapters => adapters;
}

internal sealed class WslClaudeProviderAdapter : IWslProviderAdapter
{
    public string Id => "claude";
    public string DisplayName => "Claude Code";
    public string DetectionScript => "command -v claude >/dev/null 2>&1";
    public string ReadConfigurationScript =>
        "if [ -f \"$HOME/.claude/settings.json\" ]; then cat \"$HOME/.claude/settings.json\"; fi";
    public string WriteConfigurationScript =>
        "set -eu; umask 077; d=\"$HOME/.claude\"; f=\"$d/settings.json\"; b=\"$f.ccnotify-backup\"; " +
        "mkdir -p \"$d\"; if [ -f \"$f\" ] && [ ! -f \"$b\" ]; then cp \"$f\" \"$b\"; fi; " +
        "t=\"$d/.settings-$$.tmp\"; trap 'rm -f \"$t\"' EXIT; cat > \"$t\"; mv \"$t\" \"$f\"; trap - EXIT";

    public string Install(string? configuration, WslBridgeContext bridge)
        => HookSettings.InstallWsl(configuration, bridge.CommandPath);

    public bool IsInstalled(string? configuration) => HookSettings.IsWslInstalled(configuration);

    public string Uninstall(string configuration)
        => HookSettings.UninstallWsl(configuration);
}

internal sealed class WslOpenCodeProviderAdapter : IWslProviderAdapter
{
    public string Id => "opencode";
    public string DisplayName => "OpenCode";
    public string DetectionScript => "command -v opencode >/dev/null 2>&1";
    public string ReadConfigurationScript =>
        "f=\"${XDG_CONFIG_HOME:-$HOME/.config}/opencode/plugins/ccnotify.js\"; if [ -f \"$f\" ]; then cat \"$f\"; fi";
    public string WriteConfigurationScript =>
        "set -eu; umask 077; d=\"${XDG_CONFIG_HOME:-$HOME/.config}/opencode/plugins\"; f=\"$d/ccnotify.js\"; " +
        "mkdir -p \"$d\"; t=\"$d/.ccnotify-$$.tmp\"; trap 'rm -f \"$t\"' EXIT; cat > \"$t\"; " +
        "if [ ! -s \"$t\" ]; then rm -f \"$f\" \"$t\"; trap - EXIT; exit 0; fi; " +
        "if [ -f \"$f\" ] && [ ! -f \"$f.ccnotify-backup\" ]; then cp \"$f\" \"$f.ccnotify-backup\"; fi; " +
        "mv \"$t\" \"$f\"; trap - EXIT";

    public string Install(string? configuration, WslBridgeContext bridge)
    {
        if (!string.IsNullOrEmpty(configuration) && !OpenCodePlugin.IsManaged(configuration))
            throw new InvalidOperationException(
                "The OpenCode plugin path is occupied by a file not managed by CCNotify.");
        return OpenCodePlugin.Contents(bridge.CommandPath);
    }

    public bool IsInstalled(string? configuration) => OpenCodePlugin.IsManaged(configuration);

    public string Uninstall(string configuration)
        => OpenCodePlugin.IsManaged(configuration) ? "" : configuration;
}

internal sealed class WslGeminiProviderAdapter : IWslProviderAdapter
{
    public string Id => "gemini";
    public string DisplayName => "Gemini CLI";
    public string DetectionScript => "command -v gemini >/dev/null 2>&1";
    public string ReadConfigurationScript =>
        "if [ -f \"$HOME/.gemini/settings.json\" ]; then cat \"$HOME/.gemini/settings.json\"; fi";
    public string WriteConfigurationScript =>
        "set -eu; umask 077; d=\"$HOME/.gemini\"; f=\"$d/settings.json\"; b=\"$f.ccnotify-backup\"; " +
        "mkdir -p \"$d\"; if [ -f \"$f\" ] && [ ! -f \"$b\" ]; then cp \"$f\" \"$b\"; fi; " +
        "t=\"$d/.settings-$$.tmp\"; trap 'rm -f \"$t\"' EXIT; cat > \"$t\"; mv \"$t\" \"$f\"; trap - EXIT";

    public string Install(string? configuration, WslBridgeContext bridge)
        => GeminiHookSettings.InstallWsl(configuration, bridge.CommandPath);

    public bool IsInstalled(string? configuration) => GeminiHookSettings.IsInstalled(configuration);

    public string Uninstall(string configuration)
        => GeminiHookSettings.Uninstall(configuration);
}

internal sealed class WslCodexProviderAdapter : IWslProviderAdapter
{
    public string Id => "codex";
    public string DisplayName => "Codex";
    public string DetectionScript => "command -v codex >/dev/null 2>&1";
    public string ReadConfigurationScript =>
        "if [ -f \"$HOME/.codex/config.toml\" ]; then cat \"$HOME/.codex/config.toml\"; fi";
    public string WriteConfigurationScript =>
        "set -eu; umask 077; d=\"$HOME/.codex\"; f=\"$d/config.toml\"; b=\"$f.ccnotify-backup\"; " +
        "mkdir -p \"$d\"; if [ -f \"$f\" ] && [ ! -f \"$b\" ]; then cp \"$f\" \"$b\"; fi; " +
        "t=\"$d/.config-$$.tmp\"; trap 'rm -f \"$t\"' EXIT; cat > \"$t\"; mv \"$t\" \"$f\"; trap - EXIT";

    public string Install(string? configuration, WslBridgeContext bridge)
        => CodexNotifySettings.InstallWsl(configuration, bridge.CommandPath);

    public bool IsInstalled(string? configuration) => CodexNotifySettings.IsInstalled(configuration);

    public string Uninstall(string configuration)
        => CodexNotifySettings.Uninstall(configuration);
}
