using System.ComponentModel;
using System.Diagnostics;
using System.Text;
using CCNotify.Core;

namespace CCNotify.Windows;

internal sealed record WslOperationResult(IReadOnlyList<string> Succeeded, IReadOnlyList<string> Failed)
{
    internal bool HasTargets => Succeeded.Count + Failed.Count > 0;
    internal bool IsSuccess => Failed.Count == 0;

    internal string Describe(string action)
    {
        if (!HasTargets) return "No installed WSL distributions were found.";
        var message = $"{action} {Succeeded.Count} WSL provider integration(s).";
        if (Failed.Count > 0) message += $" Failed: {string.Join(", ", Failed)}.";
        return message;
    }
}

internal sealed class WslHookInstaller
{
    private const string ReadHomeScript = "printf '%s' \"$HOME\"";
    private const string WriteBridgeScript =
        "set -eu; umask 077; d=\"$HOME/.local/bin\"; f=\"$d/ccnotify-wsl-hook\"; mkdir -p \"$d\"; " +
        "t=\"$d/.ccnotify-wsl-hook-$$.tmp\"; trap 'rm -f \"$t\"' EXIT; cat > \"$t\"; chmod 700 \"$t\"; mv \"$t\" \"$f\"; trap - EXIT";
    private const string WriteExecutablePathScript =
        "set -eu; umask 077; d=\"${XDG_CONFIG_HOME:-$HOME/.config}/ccnotify\"; mkdir -p \"$d\"; cat > \"$d/exe-path\"";
    private const string WriteDistributionScript =
        "set -eu; umask 077; d=\"${XDG_CONFIG_HOME:-$HOME/.config}/ccnotify\"; mkdir -p \"$d\"; cat > \"$d/distribution\"";
    private const string RemoveBridgeScript =
        "rm -f \"$HOME/.local/bin/ccnotify-wsl-hook\" " +
        "\"${XDG_CONFIG_HOME:-$HOME/.config}/ccnotify/exe-path\" " +
        "\"${XDG_CONFIG_HOME:-$HOME/.config}/ccnotify/distribution\"";
    private readonly WslProviderRegistry registry;

    internal WslHookInstaller() : this(WslProviderRegistry.Default()) { }

    internal WslHookInstaller(WslProviderRegistry registry) => this.registry = registry;

    internal async Task<IReadOnlyList<string>> GetDistributionsAsync()
    {
        var result = await RunWslAsync(["--list", "--quiet"], unicodeOutput: true);
        if (result.ExitCode != 0) return [];
        return result.Output.Replace("\0", "", StringComparison.Ordinal)
            .Split(['\r', '\n'], StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
            .Where(name => !name.Equals("docker-desktop", StringComparison.OrdinalIgnoreCase))
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .ToArray();
    }

    internal async Task<WslOperationResult> InstallAsync(string windowsExecutablePath)
        => await ChangeAllAsync(windowsExecutablePath, install: true);

    internal async Task<WslOperationResult> UninstallAsync()
        => await ChangeAllAsync(null, install: false);

    private async Task<WslOperationResult> ChangeAllAsync(string? windowsExecutablePath, bool install)
    {
        IReadOnlyList<string> distributions;
        try { distributions = await GetDistributionsAsync(); }
        catch (Win32Exception) { return new([], []); }

        var succeeded = new List<string>();
        var failed = new List<string>();
        foreach (var distribution in distributions)
        {
            WslBridgeContext? bridge = null;
            if (install)
            {
                try
                {
                    var home = await RunInDistributionAsync(distribution, ReadHomeScript);
                    if (home.ExitCode != 0 || string.IsNullOrWhiteSpace(home.Output))
                        throw new InvalidOperationException(home.Error);
                    var linuxPath = await RunWslAsync(["--distribution", distribution, "--", "wslpath", "-u", windowsExecutablePath!]);
                    if (linuxPath.ExitCode != 0 || string.IsNullOrWhiteSpace(linuxPath.Output))
                        throw new InvalidOperationException(linuxPath.Error);
                    await RequireSuccess(RunInDistributionAsync(distribution, WriteBridgeScript, WslBridgeScript.Contents));
                    await RequireSuccess(RunInDistributionAsync(distribution, WriteExecutablePathScript, linuxPath.Output.Trim() + "\n"));
                    await RequireSuccess(RunInDistributionAsync(distribution, WriteDistributionScript, distribution + "\n"));
                    bridge = new WslBridgeContext(
                        home.Output.TrimEnd() + "/.local/bin/ccnotify-wsl-hook", distribution);
                }
                catch
                {
                    failed.AddRange(registry.Adapters.Select(adapter => $"{distribution}/{adapter.Id}"));
                    continue;
                }
            }

            foreach (var adapter in registry.Adapters)
            {
                var target = $"{distribution}/{adapter.Id}";
                try
                {
                    var read = await RunInDistributionAsync(distribution, adapter.ReadConfigurationScript);
                    if (read.ExitCode != 0) throw new InvalidOperationException(read.Error);
                    if (!install && string.IsNullOrWhiteSpace(read.Output))
                    {
                        succeeded.Add(target);
                        continue;
                    }
                    var updated = install
                        ? adapter.Install(read.Output, bridge!)
                        : adapter.Uninstall(read.Output);
                    await RequireSuccess(RunInDistributionAsync(
                        distribution, adapter.WriteConfigurationScript, updated));
                    succeeded.Add(target);
                }
                catch { failed.Add(target); }
            }
            if (!install && !failed.Any(target => target.StartsWith(distribution + "/", StringComparison.OrdinalIgnoreCase)))
                await RunInDistributionAsync(distribution, RemoveBridgeScript);
        }
        return new(succeeded, failed);
    }

    private static async Task RequireSuccess(Task<ProcessResult> task)
    {
        var result = await task;
        if (result.ExitCode != 0) throw new InvalidOperationException(result.Error);
    }

    private static Task<ProcessResult> RunInDistributionAsync(string distribution, string script, string? input = null)
        => RunWslAsync(["--distribution", distribution, "--", "sh", "-c", script], input);

    private static async Task<ProcessResult> RunWslAsync(
        IEnumerable<string> arguments, string? input = null, bool unicodeOutput = false)
    {
        var start = new ProcessStartInfo("wsl.exe")
        {
            UseShellExecute = false,
            CreateNoWindow = true,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            RedirectStandardInput = input is not null
        };
        if (unicodeOutput) start.StandardOutputEncoding = Encoding.Unicode;
        foreach (var argument in arguments) start.ArgumentList.Add(argument);
        using var process = Process.Start(start) ?? throw new InvalidOperationException("Could not start wsl.exe.");
        if (input is not null)
        {
            await process.StandardInput.WriteAsync(input);
            process.StandardInput.Close();
        }
        var output = await process.StandardOutput.ReadToEndAsync();
        var error = await process.StandardError.ReadToEndAsync();
        await process.WaitForExitAsync();
        return new(process.ExitCode, output, error.Trim());
    }

    private sealed record ProcessResult(int ExitCode, string Output, string Error);
}
