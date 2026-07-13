using System.IO.Pipes;
using System.Text.Json;
using CCNotify.Core;

namespace CCNotify.Windows;

internal sealed class TrayApplicationContext : ApplicationContext
{
    private readonly NotifyIcon trayIcon;
    private readonly ProviderRegistry providerRegistry = ProviderRegistry.Windows();
    private readonly WslHookInstaller wslHookInstaller = new();
    private readonly MobileNotificationService mobileNotifications = new();
    private readonly CancellationTokenSource cancellation = new();
    private readonly Control dispatcher = new();
    private readonly Queue<AgentEvent> queue = new();
    private BannerForm? banner;
    private HelperForm? helper;

    internal TrayApplicationContext()
    {
        trayIcon = new NotifyIcon
        {
            Icon = Icon.ExtractAssociatedIcon(Environment.ProcessPath!) ?? SystemIcons.Information,
            Text = "CCNotify",
            Visible = true
        };
        dispatcher.CreateControl();
        trayIcon.DoubleClick += (_, _) => ShowHelper();
        RefreshMenu();
        _ = ListenForHooksAsync(cancellation.Token);
    }

    private void RefreshMenu()
    {
        var menu = new ContextMenuStrip();
        var snapshots = providerRegistry.Snapshots;
        menu.Items.Add($"CLI adapters: {snapshots.Count(item => item.IsInstalled)} of {snapshots.Count} installed").Enabled = false;
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add("Install All Adapters", null, (_, _) => RunSafely(() => providerRegistry.InstallAll(Environment.ProcessPath!)));
        menu.Items.Add("Remove All Adapters", null, (_, _) => RunSafely(providerRegistry.UninstallAll));
        menu.Items.Add("Configure WSL", null, async (_, _) => await ConfigureWslAsync());
        menu.Items.Add("Show Test Banner", null, (_, _) => Receive(TestEvent()));
        menu.Items.Add(new ToolStripSeparator());
        var startup = new ToolStripMenuItem("Launch at Login") { Checked = StartupManager.IsEnabled };
        startup.Click += (_, _) => RunSafely(() => StartupManager.SetEnabled(!StartupManager.IsEnabled));
        menu.Items.Add(startup);
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add("Helper…", null, (_, _) => ShowHelper());
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add("Quit CCNotify", null, (_, _) => ExitThread());
        trayIcon.ContextMenuStrip?.Dispose();
        trayIcon.ContextMenuStrip = menu;
    }

    private async Task ListenForHooksAsync(CancellationToken token)
    {
        while (!token.IsCancellationRequested)
        {
            try
            {
                await using var pipe = new NamedPipeServerStream(
                    HookCommand.PipeName, PipeDirection.In, 1,
                    PipeTransmissionMode.Byte, PipeOptions.Asynchronous | PipeOptions.CurrentUserOnly);
                await pipe.WaitForConnectionAsync(token);
                using var reader = new StreamReader(pipe);
                var line = await ReadLimitedLineAsync(reader, token);
                var agentEvent = line is null ? null : AgentEventJson.Deserialize(line);
                if (agentEvent is not null) PostToUi(() => Receive(agentEvent));
            }
            catch (OperationCanceledException) when (token.IsCancellationRequested) { }
            catch (IOException) { }
            catch (JsonException) { }
        }
    }

    private static async Task<string?> ReadLimitedLineAsync(StreamReader reader, CancellationToken token)
    {
        var buffer = new char[1];
        var value = new System.Text.StringBuilder();
        while (value.Length <= HookCommand.MaximumPayloadSize)
        {
            var read = await reader.ReadAsync(buffer.AsMemory(), token);
            if (read == 0 || buffer[0] == '\n') return value.ToString().TrimEnd('\r');
            value.Append(buffer[0]);
        }
        return null;
    }

    private void PostToUi(Action action)
    {
        if (!dispatcher.IsDisposed) dispatcher.BeginInvoke(action);
    }

    private void Receive(AgentEvent agentEvent)
    {
        if (agentEvent.EventType == AgentEventType.Status) return;
        // Suppress the banner while the user is already at the relevant terminal. For WSL events the
        // captured TargetWindow is whatever happened to be focused, so we instead check whether the
        // *currently* focused window is a terminal/console: looking at the terminal -> no banner,
        // switched to an IDE/browser -> banner. Native events keep the original TargetWindow check.
        var foreground = NativeMethods.GetForegroundWindow();
        var targetWindow = long.TryParse(agentEvent.Target.WindowToken, out var parsedWindow) ? parsedWindow : 0;
        var suppress = agentEvent.Source.Environment == AgentEnvironment.Wsl
            ? NativeMethods.IsTerminalWindow(foreground)
            : targetWindow != 0 && foreground == (nint)targetWindow;
        if (suppress) return;
        var retained = queue.Where(item => item.DeduplicationKey != agentEvent.DeduplicationKey).ToArray();
        queue.Clear();
        foreach (var item in retained) queue.Enqueue(item);
        if (banner?.AgentEvent.DeduplicationKey == agentEvent.DeduplicationKey) banner.Close();
        queue.Enqueue(agentEvent);
        ShowNext();
        mobileNotifications.Handle(agentEvent);
    }

    private void ShowNext()
    {
        if (banner is not null || queue.Count == 0) return;
        banner = new BannerForm(queue.Dequeue());
        banner.FormClosed += (_, _) => { banner = null; ShowNext(); };
        banner.Show();
    }

    private void ShowHelper()
    {
        if (helper is null || helper.IsDisposed)
        {
            helper = new HelperForm(providerRegistry, wslHookInstaller, mobileNotifications, Receive);
            helper.FormClosed += (_, _) => { helper = null; RefreshMenu(); };
        }
        helper.Show();
        helper.Activate();
    }

    private void RunSafely(Action action)
    {
        try { action(); RefreshMenu(); }
        catch (Exception error) { MessageBox.Show(error.Message, "CCNotify", MessageBoxButtons.OK, MessageBoxIcon.Warning); }
    }

    private async Task ConfigureWslAsync()
    {
        try
        {
            var result = await wslHookInstaller.InstallAsync(Environment.ProcessPath!);
            MessageBox.Show(result.Describe("Configured"), "CCNotify", MessageBoxButtons.OK,
                result.IsSuccess ? MessageBoxIcon.Information : MessageBoxIcon.Warning);
        }
        catch (Exception error)
        {
            MessageBox.Show(error.Message, "CCNotify", MessageBoxButtons.OK, MessageBoxIcon.Warning);
        }
    }

    private static AgentEvent TestEvent() => AgentEvent.Create(
        "ccnotify", AgentEventType.NeedsAction, "test-session", Environment.CurrentDirectory,
        "This is a test notification from CCNotify.",
        new AgentEventSource(AgentEnvironment.Windows),
        new AgentEventTarget(null, null, null, RoutingConfidence.None));

    protected override void ExitThreadCore()
    {
        cancellation.Cancel();
        trayIcon.Visible = false;
        trayIcon.Dispose();
        dispatcher.Dispose();
        mobileNotifications.Dispose();
        base.ExitThreadCore();
    }
}
