# CCNotify

CCNotify is a native macOS menu bar app that shows a clickable banner when a Claude Code session in Terminal.app needs attention. Clicking the banner selects the exact Terminal window and tab using its TTY.

## Requirements

- macOS 13 or newer
- Claude Code with hook support
- System Terminal.app

## Build and run

```bash
chmod +x scripts/build-app.sh
./scripts/build-app.sh
open dist/CCNotify.app
```

## Build the DMG installer

```bash
chmod +x scripts/*.sh scripts/*.swift
./scripts/build-dmg.sh
```

The finished installer is written to `dist/CCNotify-0.1.0.dmg`. It contains the app and an Applications shortcut in a custom Finder layout.

The local build is ad-hoc signed. Before public distribution, sign `CCNotify.app` with an Apple Developer ID Application certificate, build the DMG, sign the DMG with the same identity, submit it to Apple notary service, and staple the notarization ticket. Without those steps, Gatekeeper may warn recipients that the developer cannot be verified.

From the bell icon in the menu bar:

1. Choose **Install Hook**.
2. Optionally enable **Launch at Login**.
3. Choose **Show Test Banner** to verify the UI.
4. Open **Helper…** for an explanation of hooks, privacy, Terminal permissions, and setup actions.

The first real notification may cause macOS to ask whether CCNotify can control Terminal. Allow it so clicking a banner can select the correct tab.

The hook can also be managed from the command line:

```bash
/Applications/CCNotify.app/Contents/MacOS/CCNotify --install-hook
/Applications/CCNotify.app/Contents/MacOS/CCNotify --uninstall-hook
```

CCNotify adds `permission_prompt` and `idle_prompt` handlers to `~/.claude/settings.json`. Existing settings and hooks are preserved. A backup is created as `settings.json.ccnotify-backup` before the first change.

## Development

```bash
swift test
swift build
```
