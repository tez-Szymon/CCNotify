using CCNotify.Core;

namespace CCNotify.Windows;

internal enum ProviderCapability
{
    NeedsAction,
    Completion,
    Failure,
    Status
}

internal enum ProviderCapabilityLevel
{
    Rich,
    ActionAndCompletion,
    CompletionOnly,
    Experimental
}

internal static class ProviderCapabilityLevelExtensions
{
    internal static string DisplayName(this ProviderCapabilityLevel level) => level switch
    {
        ProviderCapabilityLevel.Rich => "Rich",
        ProviderCapabilityLevel.ActionAndCompletion => "Action + completion",
        ProviderCapabilityLevel.CompletionOnly => "Completion only",
        _ => "Experimental"
    };
}

internal sealed record ProviderDescriptor(
    string Id,
    string DisplayName,
    IReadOnlySet<ProviderCapability> Capabilities,
    ProviderCapabilityLevel CapabilityLevel);

internal sealed record ProviderAdapterSnapshot(ProviderDescriptor Descriptor, bool IsInstalled);

internal sealed record ProviderEventContext(
    long TargetWindow,
    AgentEventSource Source,
    string? Terminal = null,
    string? SessionToken = null)
{
    internal AgentEventTarget Target => new(
        Terminal,
        null,
        SessionToken ?? (TargetWindow == 0 ? null : TargetWindow.ToString()),
        SessionToken is not null
            ? RoutingConfidence.Session
            : TargetWindow == 0 ? RoutingConfidence.None : RoutingConfidence.Window);
}

internal interface IProviderAdapter
{
    ProviderDescriptor Descriptor { get; }
    bool IsInstalled();
    void Install(string executablePath);
    void Uninstall();
    AgentEvent? Normalize(string payload, ProviderEventContext context);
}

internal sealed class ProviderRegistry
{
    private readonly IReadOnlyList<IProviderAdapter> adapters;

    internal ProviderRegistry(IEnumerable<IProviderAdapter> adapters)
    {
        this.adapters = adapters.ToArray();
    }

    internal static ProviderRegistry Windows() => new([
        new ClaudeProviderAdapter(),
        new OpenCodeProviderAdapter(),
        new GeminiProviderAdapter(),
        new CodexProviderAdapter()
    ]);

    internal IReadOnlyList<IProviderAdapter> Adapters => adapters;
    internal IReadOnlyList<ProviderAdapterSnapshot> Snapshots => adapters
        .Select(adapter => new ProviderAdapterSnapshot(adapter.Descriptor, adapter.IsInstalled()))
        .ToArray();

    internal IProviderAdapter? Find(string provider)
        => adapters.FirstOrDefault(adapter => adapter.Descriptor.Id == provider);

    internal void Install(string provider, string executablePath)
        => (Find(provider) ?? throw new InvalidOperationException($"Unknown CLI provider: {provider}."))
            .Install(executablePath);

    internal void Uninstall(string provider)
        => (Find(provider) ?? throw new InvalidOperationException($"Unknown CLI provider: {provider}."))
            .Uninstall();

    internal void InstallAll(string executablePath)
        => PerformAll(adapter => adapter.Install(executablePath));

    internal void UninstallAll()
        => PerformAll(adapter => adapter.Uninstall());

    private void PerformAll(Action<IProviderAdapter> operation)
    {
        var failures = new List<string>();
        foreach (var adapter in adapters)
        {
            try { operation(adapter); }
            catch (Exception error) { failures.Add($"{adapter.Descriptor.DisplayName}: {error.Message}"); }
        }
        if (failures.Count > 0) throw new InvalidOperationException(string.Join(Environment.NewLine, failures));
    }
}
