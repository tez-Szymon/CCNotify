using CCNotify.Core;

namespace CCNotify.Windows;

internal sealed record WslBridgeContext(string CommandPath, string Distribution);

internal interface IWslProviderAdapter
{
    string Id { get; }
    string DisplayName { get; }
    string ReadConfigurationScript { get; }
    string WriteConfigurationScript { get; }
    string Install(string? configuration, WslBridgeContext bridge);
    string Uninstall(string configuration);
}

internal sealed class WslProviderRegistry
{
    private readonly IReadOnlyList<IWslProviderAdapter> adapters;

    internal WslProviderRegistry(IEnumerable<IWslProviderAdapter> adapters)
        => this.adapters = adapters.ToArray();

    internal static WslProviderRegistry Default() => new([new WslClaudeProviderAdapter()]);

    internal IReadOnlyList<IWslProviderAdapter> Adapters => adapters;
}

internal sealed class WslClaudeProviderAdapter : IWslProviderAdapter
{
    public string Id => "claude";
    public string DisplayName => "Claude Code";
    public string ReadConfigurationScript =>
        "if [ -f \"$HOME/.claude/settings.json\" ]; then cat \"$HOME/.claude/settings.json\"; fi";
    public string WriteConfigurationScript =>
        "set -eu; umask 077; d=\"$HOME/.claude\"; f=\"$d/settings.json\"; b=\"$f.ccnotify-backup\"; " +
        "mkdir -p \"$d\"; if [ -f \"$f\" ] && [ ! -f \"$b\" ]; then cp \"$f\" \"$b\"; fi; " +
        "t=\"$d/.settings-$$.tmp\"; trap 'rm -f \"$t\"' EXIT; cat > \"$t\"; mv \"$t\" \"$f\"; trap - EXIT";

    public string Install(string? configuration, WslBridgeContext bridge)
        => HookSettings.InstallWsl(configuration, bridge.CommandPath);

    public string Uninstall(string configuration)
        => HookSettings.UninstallWsl(configuration);
}
