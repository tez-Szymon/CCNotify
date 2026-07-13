using System.Diagnostics;
using System.IO.Pipes;
using System.Text.Json;
using CCNotify.Core;

namespace CCNotify.Windows;

internal static class HookCommand
{
    internal const string PipeName = "CCNotify-Hook-8A7D2F5C";
    internal const int MaximumPayloadSize = 64 * 1024;

    internal static async Task<int> RunAsync(string[] arguments)
    {
        var provider = ValueAfter("--provider", arguments) ?? "claude";
        var payload = arguments.Contains("--payload-argument")
            ? arguments.LastOrDefault() ?? ""
            : await Console.In.ReadToEndAsync();
        if (payload.Length > MaximumPayloadSize) return Finish(provider, payload, arguments);

        var fromWsl = arguments.Contains("--from-wsl");
        var distribution = ValueAfter("--distribution", arguments);
        var sessionToken = ValueAfter("--wt-session", arguments);
        var source = new AgentEventSource(
            fromWsl ? AgentEnvironment.Wsl : AgentEnvironment.Windows,
            distribution);
        var context = new ProviderEventContext(
            NativeMethods.GetForegroundWindow(), source,
            sessionToken is null ? null : "windows-terminal", sessionToken);
        var adapter = ProviderRegistry.Windows().Find(provider);
        var agentEvent = adapter?.Normalize(payload, context);
        if (agentEvent is null) return Finish(provider, payload, arguments);

        if (await SendAsync(agentEvent, 250)) return Finish(provider, payload, arguments);
        try
        {
            Process.Start(new ProcessStartInfo(Environment.ProcessPath!)
            {
                Arguments = "--background",
                UseShellExecute = true,
                WindowStyle = ProcessWindowStyle.Hidden
            });
        }
        catch { return Finish(provider, payload, arguments); }

        for (var attempt = 0; attempt < 8; attempt++)
        {
            await Task.Delay(150);
            if (await SendAsync(agentEvent, 250)) break;
        }
        return Finish(provider, payload, arguments);
    }

    private static int Finish(string provider, string payload, string[] arguments)
    {
        if (provider == "codex") ForwardCodexNotification(payload, arguments);
        if (provider == "gemini") Console.Out.WriteLine("{}");
        return 0;
    }

    private static void ForwardCodexNotification(string payload, string[] arguments)
    {
        try
        {
            var encoded = ValueAfter("--forward-notify", arguments);
            if (encoded is null) return;
            var command = JsonSerializer.Deserialize<string[]>(Convert.FromBase64String(encoded));
            if (command is not { Length: > 0 } || string.IsNullOrWhiteSpace(command[0])) return;
            var start = new ProcessStartInfo(command[0]) { UseShellExecute = false, CreateNoWindow = true };
            foreach (var argument in command.Skip(1)) start.ArgumentList.Add(argument);
            start.ArgumentList.Add(payload);
            Process.Start(start);
        }
        catch { /* Preserve fail-open semantics for both notification commands. */ }
    }

    private static string? ValueAfter(string option, IReadOnlyList<string> arguments)
    {
        for (var index = 0; index + 1 < arguments.Count; index++)
            if (arguments[index] == option) return arguments[index + 1];
        return null;
    }

    private static async Task<bool> SendAsync(AgentEvent agentEvent, int timeout)
    {
        try
        {
            await using var pipe = new NamedPipeClientStream(
                ".", PipeName, PipeDirection.Out, PipeOptions.Asynchronous | PipeOptions.CurrentUserOnly);
            await pipe.ConnectAsync(timeout);
            await using var writer = new StreamWriter(pipe) { AutoFlush = true };
            await writer.WriteLineAsync(AgentEventJson.Serialize(agentEvent));
            return true;
        }
        catch (Exception error) when (error is IOException or TimeoutException)
        {
            return false;
        }
    }
}
