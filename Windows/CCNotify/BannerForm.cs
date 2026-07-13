using CCNotify.Core;

namespace CCNotify.Windows;

internal sealed class BannerForm : Form
{
    internal AgentEvent AgentEvent { get; }

    internal BannerForm(AgentEvent agentEvent)
    {
        AgentEvent = agentEvent;
        AutoScaleMode = AutoScaleMode.Dpi;
        BackColor = Color.FromArgb(35, 35, 38);
        ForeColor = Color.White;
        FormBorderStyle = FormBorderStyle.None;
        ShowInTaskbar = false;
        StartPosition = FormStartPosition.Manual;
        TopMost = true;
        ClientSize = new Size(390, 116);
        Padding = new Padding(16, 12, 12, 12);

        var icon = new Label { Text = "●", ForeColor = Color.Orange, Font = new Font("Segoe UI", 18), AutoSize = true, Location = new Point(16, 15) };
        var title = Label(agentEvent.Title, 14, FontStyle.Bold, new Point(53, 14), new Size(290, 22));
        var project = Label(agentEvent.ProjectName, 11, FontStyle.Bold, new Point(53, 39), new Size(305, 19));
        project.ForeColor = Color.Gainsboro;
        var message = Label(agentEvent.Message, 10, FontStyle.Regular, new Point(53, 61), new Size(310, 42));
        message.ForeColor = Color.Silver;
        var close = new Button
        {
            Text = "×", FlatStyle = FlatStyle.Flat, ForeColor = Color.Gainsboro, BackColor = BackColor,
            TabStop = false, Location = new Point(351, 7), Size = new Size(31, 29)
        };
        close.FlatAppearance.BorderSize = 0;
        close.Click += (_, _) => Close();

        Controls.AddRange([icon, title, project, message, close]);
        foreach (Control control in new Control[] { this, icon, title, project, message }) control.Click += (_, _) => OpenTerminal();
        Shown += (_, _) => PositionBanner();
    }

    protected override bool ShowWithoutActivation => true;

    private static Label Label(string text, float size, FontStyle style, Point location, Size bounds) => new()
    {
        Text = text, Font = new Font("Segoe UI", size, style), AutoEllipsis = true,
        Location = location, Size = bounds, BackColor = Color.Transparent
    };

    private void PositionBanner()
    {
        var area = Screen.FromPoint(Cursor.Position).WorkingArea;
        Location = new Point(area.Right - Width - 18, area.Top + 18);
        using var path = new System.Drawing.Drawing2D.GraphicsPath();
        const int radius = 14;
        path.AddArc(0, 0, radius * 2, radius * 2, 180, 90);
        path.AddArc(Width - radius * 2, 0, radius * 2, radius * 2, 270, 90);
        path.AddArc(Width - radius * 2, Height - radius * 2, radius * 2, radius * 2, 0, 90);
        path.AddArc(0, Height - radius * 2, radius * 2, radius * 2, 90, 90);
        path.CloseFigure();
        Region = new Region(path);
    }

    private void OpenTerminal()
    {
        // For WSL events the captured TargetWindow is whatever was focused when the hook fired (not
        // the WSL terminal), so fall back to the most recent terminal window instead.
        var target = long.TryParse(AgentEvent.Target.WindowToken, out var parsed) ? parsed : 0;
        var window = AgentEvent.Source.Environment == AgentEnvironment.Wsl
            ? NativeMethods.FindTerminalWindow()
            : (nint)target;
        if (window != 0 && NativeMethods.IsWindow(window))
        {
            if (NativeMethods.IsIconic(window)) NativeMethods.ShowWindow(window, NativeMethods.Restore);
            NativeMethods.SetForegroundWindow(window);
        }
        Close();
    }
}
