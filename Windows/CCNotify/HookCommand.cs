using System.Diagnostics;
using System.IO.Pipes;
using System.Text.Json;
using CCNotify.Core;

namespace CCNotify.Windows;

internal static class HookCommand
{
    internal const string PipeName = "CCNotify-Hook-8A7D2F5C";

    internal static async Task<int> RunAsync(bool fromWsl = false)
    {
        var payload = await Console.In.ReadToEndAsync();
        var hookEvent = HookEvent.FromHookPayload(payload, NativeMethods.GetForegroundWindow(), fromWsl);
        if (hookEvent is null) return 0;

        if (await SendAsync(hookEvent, 250)) return 0;
        Process.Start(new ProcessStartInfo(Environment.ProcessPath!)
        {
            Arguments = "--background",
            UseShellExecute = true,
            WindowStyle = ProcessWindowStyle.Hidden
        });
        for (var attempt = 0; attempt < 8; attempt++)
        {
            await Task.Delay(150);
            if (await SendAsync(hookEvent, 250)) return 0;
        }
        return 1;
    }

    private static async Task<bool> SendAsync(HookEvent hookEvent, int timeout)
    {
        try
        {
            await using var pipe = new NamedPipeClientStream(".", PipeName, PipeDirection.Out, PipeOptions.Asynchronous);
            await pipe.ConnectAsync(timeout);
            await using var writer = new StreamWriter(pipe) { AutoFlush = true };
            await writer.WriteLineAsync(JsonSerializer.Serialize(hookEvent));
            return true;
        }
        catch (Exception error) when (error is IOException or TimeoutException)
        {
            return false;
        }
    }
}
