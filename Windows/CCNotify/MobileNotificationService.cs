using System.Net.Http.Headers;
using System.Net.Http.Json;
using CCNotify.Core;

namespace CCNotify.Windows;

internal sealed class MobileNotificationService : IDisposable
{
    private static readonly Uri RelayUri = new("https://ccnotify-mobile.vercel.app");
    private readonly HttpClient client = new() { BaseAddress = RelayUri, Timeout = TimeSpan.FromSeconds(12) };
    private readonly AppSettings settings = AppSettings.Load();

    internal bool IsPaired => !string.IsNullOrEmpty(settings.ChannelId) && !string.IsNullOrEmpty(settings.Token);
    internal bool Enabled { get => settings.MobileEnabled; set { settings.MobileEnabled = value; settings.Save(); } }
    internal string RelayUrl => RelayUri.ToString();

    internal async Task<string> PairAsync(string code)
    {
        var normalized = new string(code.ToUpperInvariant().Where(char.IsLetterOrDigit).Take(8).ToArray());
        if (normalized.Length != 8) return "Enter the eight-character code shown on your phone.";
        try
        {
            using var response = await client.PostAsJsonAsync("api/pairing/complete", new { code = normalized });
            var result = await ReadAsync<PairResponse>(response);
            settings.ChannelId = result.ChannelId;
            settings.Token = result.Token;
            settings.MobileEnabled = true;
            settings.Save();
            return "Phone paired successfully.";
        }
        catch (Exception error) { return error.Message; }
    }

    internal void Unpair()
    {
        settings.ChannelId = null;
        settings.Token = null;
        settings.Save();
    }

    internal async Task<string> SendTestAsync()
    {
        if (!IsPaired) return "Pair a phone first.";
        try
        {
            await SendAsync("CCNotify", "unknown", "Mobile notifications are working.");
            return "Test notification sent.";
        }
        catch (Exception error) { return error.Message; }
    }

    internal void Handle(HookEvent hookEvent)
    {
        if (!Enabled || !IsPaired) return;
        _ = Task.Run(async () =>
        {
            var remaining = TimeSpan.FromSeconds(15) - NativeMethods.IdleTime();
            if (remaining > TimeSpan.Zero) await Task.Delay(remaining);
            if (NativeMethods.IdleTime() < TimeSpan.FromSeconds(15)) return;
            var message = hookEvent.NotificationType switch
            {
                "permission_prompt" => "Claude Code needs your permission to continue.",
                "idle_prompt" => "Claude Code has finished and is waiting for your next prompt.",
                _ => "Claude Code needs your attention."
            };
            try { await SendAsync(hookEvent.ProjectName, hookEvent.NotificationType, message); }
            catch { /* Desktop notifications must not fail because the optional relay did. */ }
        });
    }

    private async Task SendAsync(string project, string eventType, string message)
    {
        using var request = new HttpRequestMessage(HttpMethod.Post, $"api/channels/{settings.ChannelId}/notify")
        {
            Content = JsonContent.Create(new
            {
                projectName = new string(project.Take(100).ToArray()),
                eventType = eventType is "permission_prompt" or "idle_prompt" ? eventType : "unknown",
                message,
                timestamp = DateTimeOffset.UtcNow
            })
        };
        request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", settings.Token);
        using var response = await client.SendAsync(request);
        await ReadAsync<SendResponse>(response);
    }

    private static async Task<T> ReadAsync<T>(HttpResponseMessage response)
    {
        if (!response.IsSuccessStatusCode)
        {
            var error = await response.Content.ReadFromJsonAsync<ErrorResponse>();
            throw new InvalidOperationException(error?.Error ?? $"Relay request failed ({(int)response.StatusCode}).");
        }
        return await response.Content.ReadFromJsonAsync<T>() ?? throw new InvalidDataException("The relay returned an invalid response.");
    }

    public void Dispose() => client.Dispose();
    private sealed record PairResponse(string ChannelId, string Token);
    private sealed record SendResponse(bool Sent);
    private sealed record ErrorResponse(string Error);
}
