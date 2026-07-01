# CCNotify on WSL

> Current Windows installers configure WSL automatically and the Windows app also
> provides a **Configure WSL** action. The scripts in this directory are retained
> as a manual fallback for older installations and are not needed in normal use.

Run Claude Code inside WSL and still get the native Windows CCNotify banner,
terminal refocus, idle gating, and iPhone relay — without duplicating any of
that logic on Linux.

## How it works

When Claude Code runs inside WSL, its `Notification` hook fires **inside Linux**,
but the terminal window (Windows Terminal, VS Code, …) lives on **Windows**. This
bridge installs a tiny hook into the Linux `~/.claude/settings.json` that forwards
the event to the already-installed `CCNotify.exe` through WSL interop:

```
Claude Code (WSL)  ──hook payload on stdin──▶  ccnotify-wsl-hook (shim)
                                                      │  pipes stdin
                                                      ▼
                                          CCNotify.exe --hook  (WSL interop)
                                                      │  captures foreground window
                                                      ▼  named pipe
                                          CCNotify.exe tray  ──▶  banner + refocus + idle + phone
```

`GetForegroundWindow()` is global, so the Windows app captures whichever terminal
window currently has focus — exactly as it does for native Windows sessions.

## Requirements

- The Windows **CCNotify app installed and running** (build/install it from the
  `Windows/` project or the Inno Setup installer). Launch at Login is recommended.
- WSL with interop enabled (default).
- `python3` in the WSL distro (used only to merge `settings.json`).

## Install

```bash
cd Linux
./install.sh                 # auto-detects CCNotify.exe (registry / LOCALAPPDATA / PATH)
./install.sh --exe '/mnt/c/Users/<user>/AppData/Local/Programs/CCNotify/CCNotify.exe'
```

Then verify and test:

```bash
./install.sh status
./install.sh test           # move focus off the terminal to see the banner
```

Uninstall:

```bash
./install.sh uninstall
```

## Notes

- The banner is intentionally suppressed while a terminal/console window is focused
  (you are already at the prompt). Switch to an IDE or browser and the banner shows.
  This is driven by the `--from-wsl` flag the shim adds, which makes the Windows app
  decide by the currently focused window's class rather than the captured target
  window. The iPhone relay only fires after 15 s of **Windows** idle.
- The hook never breaks a Claude session: if `CCNotify.exe` is missing or interop
  is off, the shim exits silently. Set `CCNOTIFY_DEBUG=1` to log to
  `~/.cache/ccnotify/hook.log`.
- `CCNOTIFY_WINDOWS_EXE` overrides the exe path both at install time and at runtime
  in the shim.

## Tests

```bash
python3 -m unittest discover -s tests -p 'test_*.py'
```
