using CCNotify.Core;

namespace CCNotify.Windows;

internal sealed class HelperForm : Form
{
    private readonly HookInstaller hookInstaller;
    private readonly WslHookInstaller wslHookInstaller;
    private readonly MobileNotificationService mobile;
    private readonly Action<HookEvent> showBanner;
    private readonly Label hookStatus = new() { AutoSize = true };
    private readonly Label startupStatus = new() { AutoSize = true };
    private readonly Label wslStatus = new() { AutoSize = true };
    private readonly Label mobileStatus = new() { AutoSize = true };
    private readonly TextBox pairingCode = new() { Width = 140, CharacterCasing = CharacterCasing.Upper, MaxLength = 9 };
    private readonly CheckBox mobileEnabled = new() { Text = "Send after this PC has been idle for 15 seconds", AutoSize = true };

    internal HelperForm(HookInstaller hookInstaller, WslHookInstaller wslHookInstaller, MobileNotificationService mobile, Action<HookEvent> showBanner)
    {
        this.hookInstaller = hookInstaller;
        this.wslHookInstaller = wslHookInstaller;
        this.mobile = mobile;
        this.showBanner = showBanner;
        Text = "CCNotify Helper";
        Icon = Icon.ExtractAssociatedIcon(Environment.ProcessPath!) ?? SystemIcons.Information;
        StartPosition = FormStartPosition.CenterScreen;
        MinimumSize = new Size(600, 560);
        ClientSize = new Size(640, 610);
        AutoScroll = true;
        Font = new Font("Segoe UI", 10);

        var content = new FlowLayoutPanel
        {
            Dock = DockStyle.Fill, FlowDirection = FlowDirection.TopDown, WrapContents = false,
            AutoScroll = true, Padding = new Padding(24)
        };
        content.Controls.Add(Heading("CCNotify Helper", "Connect Claude Code notifications to Windows and your phone."));
        content.Controls.Add(SetupPanel());
        content.Controls.Add(MobilePanel());
        content.Controls.Add(InformationPanel("What are Claude Code hooks?",
            "Hooks are local commands Claude Code runs for specific events. CCNotify installs permission and idle notification hooks while preserving your existing settings."));
        content.Controls.Add(InformationPanel("Privacy",
            "CCNotify never reads transcripts, prompts, source files, or Claude credentials. The relay receives only a project name, generic event type, message, and timestamp. The relay token is protected with Windows Data Protection API."));
        content.Controls.Add(InformationPanel("Returning to the terminal",
            "CCNotify records the foreground terminal window when the hook fires. Clicking its banner restores that exact Windows Terminal, PowerShell, or console window when Windows allows foreground activation."));
        Controls.Add(content);
        RefreshStatus();
        _ = RefreshWslStatusAsync();
    }

    private Control SetupPanel()
    {
        var panel = Section("Setup", 205);
        hookStatus.Location = new Point(16, 34);
        startupStatus.Location = new Point(16, 60);
        var install = Button("Install / Repair Hook", 16, 92, () => Run(() => hookInstaller.Install(Environment.ProcessPath!)));
        var remove = Button("Remove Hook", 174, 92, () => Run(hookInstaller.Uninstall));
        var startup = Button("Toggle Launch at Login", 285, 92, () => Run(() => StartupManager.SetEnabled(!StartupManager.IsEnabled)));
        var test = Button("Show Test Banner", 446, 92, ShowTest);
        wslStatus.Location = new Point(16, 132);
        wslStatus.Text = "WSL: Checking…";
        var configureWsl = Button("Configure WSL", 16, 158, ConfigureWslAsync);
        panel.Controls.AddRange([hookStatus, startupStatus, install, remove, startup, test, wslStatus, configureWsl]);
        return panel;
    }

    private Control MobilePanel()
    {
        var panel = Section("Mobile notifications", 175);
        mobileStatus.Location = new Point(16, 34);
        pairingCode.Location = new Point(16, 65);
        var pair = Button("Pair Phone", 166, 63, async () => { mobileStatus.Text = "Pairing…"; mobileStatus.Text = await mobile.PairAsync(pairingCode.Text); RefreshStatus(keepMobileMessage: true); });
        var test = Button("Send Mobile Test", 265, 63, async () => { mobileStatus.Text = "Sending…"; mobileStatus.Text = await mobile.SendTestAsync(); });
        var unpair = Button("Disconnect", 405, 63, () => { mobile.Unpair(); RefreshStatus(); });
        mobileEnabled.Location = new Point(16, 108);
        mobileEnabled.CheckedChanged += (_, _) => mobile.Enabled = mobileEnabled.Checked;
        var relay = new Label { Text = $"Relay: {mobile.RelayUrl}", AutoSize = true, ForeColor = Color.DimGray, Location = new Point(16, 139) };
        panel.Controls.AddRange([mobileStatus, pairingCode, pair, test, unpair, mobileEnabled, relay]);
        return panel;
    }

    private static Panel Section(string title, int height) => new()
    {
        Width = 565, Height = height, BorderStyle = BorderStyle.FixedSingle,
        Margin = new Padding(0, 8, 0, 8), Controls = { new Label { Text = title, Font = new Font("Segoe UI", 11, FontStyle.Bold), AutoSize = true, Location = new Point(12, 8) } }
    };

    private static Control Heading(string title, string subtitle)
    {
        var panel = new Panel { Width = 565, Height = 74 };
        panel.Controls.Add(new Label { Text = title, Font = new Font("Segoe UI", 20, FontStyle.Bold), AutoSize = true, Location = new Point(0, 0) });
        panel.Controls.Add(new Label { Text = subtitle, AutoSize = true, ForeColor = Color.DimGray, Location = new Point(2, 42) });
        return panel;
    }

    private static Control InformationPanel(string title, string text)
    {
        var panel = Section(title, 100);
        panel.Controls.Add(new Label { Text = text, AutoSize = false, Size = new Size(530, 55), Location = new Point(16, 36), ForeColor = Color.DimGray });
        return panel;
    }

    private static Button Button(string text, int x, int y, Action action)
    {
        var button = new Button { Text = text, AutoSize = true, Location = new Point(x, y) };
        button.Click += (_, _) => action();
        return button;
    }

    private static Button Button(string text, int x, int y, Func<Task> action)
    {
        var button = new Button { Text = text, AutoSize = true, Location = new Point(x, y) };
        button.Click += async (_, _) => { button.Enabled = false; try { await action(); } finally { button.Enabled = true; } };
        return button;
    }

    private void Run(Action action)
    {
        try { action(); RefreshStatus(); }
        catch (Exception error) { MessageBox.Show(this, error.Message, "CCNotify", MessageBoxButtons.OK, MessageBoxIcon.Warning); }
    }

    private void RefreshStatus(bool keepMobileMessage = false)
    {
        hookStatus.Text = $"Claude Code hook: {(hookInstaller.IsInstalled() ? "Installed" : "Not installed")}";
        startupStatus.Text = $"Launch at login: {(StartupManager.IsEnabled ? "Enabled" : "Disabled")}";
        if (!keepMobileMessage) mobileStatus.Text = $"Phone companion: {(mobile.IsPaired ? "Paired" : "Not paired")}";
        mobileEnabled.Checked = mobile.Enabled;
    }

    private async Task ConfigureWslAsync()
    {
        wslStatus.Text = "WSL: Configuring…";
        try
        {
            var result = await wslHookInstaller.InstallAsync(Environment.ProcessPath!);
            wslStatus.Text = result.Describe("Configured");
            if (!result.IsSuccess)
                MessageBox.Show(this, wslStatus.Text, "CCNotify", MessageBoxButtons.OK, MessageBoxIcon.Warning);
        }
        catch (Exception error)
        {
            wslStatus.Text = "WSL: Configuration failed";
            MessageBox.Show(this, error.Message, "CCNotify", MessageBoxButtons.OK, MessageBoxIcon.Warning);
        }
    }

    private async Task RefreshWslStatusAsync()
    {
        try
        {
            var distributions = await wslHookInstaller.GetDistributionsAsync();
            wslStatus.Text = distributions.Count == 0
                ? "WSL: No installed distributions found"
                : $"WSL: {distributions.Count} distribution(s) available";
        }
        catch { wslStatus.Text = "WSL: Not available"; }
    }

    private void ShowTest() => showBanner(new HookEvent(
        Guid.NewGuid(), "test-session", Environment.CurrentDirectory, "permission_prompt",
        "This is a test notification from CCNotify.", 0, DateTimeOffset.UtcNow));
}
