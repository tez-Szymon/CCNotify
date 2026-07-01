using System.IO.Pipes;
using System.Text.Json;
using CCNotify.Core;

namespace CCNotify.Windows;

internal sealed class TrayApplicationContext : ApplicationContext
{
    private readonly NotifyIcon trayIcon;
    private readonly HookInstaller hookInstaller = new();
    private readonly WslHookInstaller wslHookInstaller = new();
    private readonly MobileNotificationService mobileNotifications = new();
    private readonly CancellationTokenSource cancellation = new();
    private readonly Control dispatcher = new();
    private readonly Queue<HookEvent> queue = new();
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
        menu.Items.Add(hookInstaller.IsInstalled() ? "Claude Code hook: installed" : "Claude Code hook: not installed").Enabled = false;
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add("Install Hook", null, (_, _) => RunSafely(() => hookInstaller.Install(Environment.ProcessPath!)));
        menu.Items.Add("Remove Hook", null, (_, _) => RunSafely(hookInstaller.Uninstall));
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
                    PipeTransmissionMode.Byte, PipeOptions.Asynchronous);
                await pipe.WaitForConnectionAsync(token);
                using var reader = new StreamReader(pipe);
                var line = await reader.ReadLineAsync(token);
                var hookEvent = line is null ? null : JsonSerializer.Deserialize<HookEvent>(line);
                if (hookEvent is not null) PostToUi(() => Receive(hookEvent));
            }
            catch (OperationCanceledException) when (token.IsCancellationRequested) { }
            catch (IOException) { }
            catch (JsonException) { }
        }
    }

    private void PostToUi(Action action)
    {
        if (!dispatcher.IsDisposed) dispatcher.BeginInvoke(action);
    }

    private void Receive(HookEvent hookEvent)
    {
        // Suppress the banner while the user is already at the relevant terminal. For WSL events the
        // captured TargetWindow is whatever happened to be focused, so we instead check whether the
        // *currently* focused window is a terminal/console: looking at the terminal -> no banner,
        // switched to an IDE/browser -> banner. Native events keep the original TargetWindow check.
        var foreground = NativeMethods.GetForegroundWindow();
        var suppress = hookEvent.FromWsl
            ? NativeMethods.IsTerminalWindow(foreground)
            : hookEvent.TargetWindow != 0 && foreground == (nint)hookEvent.TargetWindow;
        if (suppress) return;
        var retained = queue.Where(item => item.SessionId != hookEvent.SessionId).ToArray();
        queue.Clear();
        foreach (var item in retained) queue.Enqueue(item);
        if (banner?.HookEvent.SessionId == hookEvent.SessionId) banner.Close();
        queue.Enqueue(hookEvent);
        ShowNext();
        mobileNotifications.Handle(hookEvent);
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
            helper = new HelperForm(hookInstaller, wslHookInstaller, mobileNotifications, Receive);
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

    private static HookEvent TestEvent() => new(
        Guid.NewGuid(), "test-session", Environment.CurrentDirectory, "permission_prompt",
        "This is a test notification from CCNotify.", 0, DateTimeOffset.UtcNow);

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
