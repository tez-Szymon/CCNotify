using System.Runtime.InteropServices;
using System.Text;

namespace CCNotify.Windows;

internal static class NativeMethods
{
    [DllImport("user32.dll")] internal static extern nint GetForegroundWindow();
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] internal static extern int GetClassName(nint hWnd, StringBuilder className, int maxCount);
    [DllImport("user32.dll")] [return: MarshalAs(UnmanagedType.Bool)] private static extern bool EnumWindows(EnumWindowsProc callback, nint lParam);
    [DllImport("user32.dll")] [return: MarshalAs(UnmanagedType.Bool)] private static extern bool IsWindowVisible(nint hWnd);

    private delegate bool EnumWindowsProc(nint hWnd, nint lParam);
    [DllImport("user32.dll")] [return: MarshalAs(UnmanagedType.Bool)] internal static extern bool IsWindow(nint hWnd);
    [DllImport("user32.dll")] [return: MarshalAs(UnmanagedType.Bool)] internal static extern bool IsIconic(nint hWnd);
    [DllImport("user32.dll")] [return: MarshalAs(UnmanagedType.Bool)] internal static extern bool ShowWindow(nint hWnd, int command);
    [DllImport("user32.dll")] [return: MarshalAs(UnmanagedType.Bool)] internal static extern bool SetForegroundWindow(nint hWnd);
    [DllImport("user32.dll")] internal static extern bool GetLastInputInfo(ref LastInputInfo info);

    internal const int Restore = 9;

    // Top-level window classes for terminal/console hosts. Used to decide whether a WSL banner
    // should be suppressed: while a terminal is focused the user is at the prompt, so no banner.
    private static readonly string[] TerminalWindowClasses =
    [
        "CASCADIA_HOSTING_WINDOW_CLASS", // Windows Terminal
        "ConsoleWindowClass",            // conhost / classic console window
    ];

    internal static bool IsTerminalWindow(nint hWnd)
    {
        if (hWnd == 0) return false;
        var buffer = new StringBuilder(256);
        return GetClassName(hWnd, buffer, buffer.Capacity) > 0
            && TerminalWindowClasses.Contains(buffer.ToString());
    }

    // The topmost visible terminal/console window in Z-order, i.e. the most recently used one.
    // Used to refocus a WSL session, whose real terminal window cannot be captured at hook time.
    internal static nint FindTerminalWindow()
    {
        nint found = 0;
        EnumWindows((hWnd, _) =>
        {
            if (IsWindowVisible(hWnd) && IsTerminalWindow(hWnd))
            {
                found = hWnd;
                return false; // stop at the first (topmost) match
            }
            return true;
        }, 0);
        return found;
    }

    [StructLayout(LayoutKind.Sequential)]
    internal struct LastInputInfo
    {
        internal uint Size;
        internal uint Time;
    }

    internal static TimeSpan IdleTime()
    {
        var info = new LastInputInfo { Size = (uint)Marshal.SizeOf<LastInputInfo>() };
        return GetLastInputInfo(ref info)
            ? TimeSpan.FromMilliseconds(unchecked((uint)Environment.TickCount - info.Time))
            : TimeSpan.Zero;
    }
}
