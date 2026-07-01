# CCNotify

CCNotify is a native macOS and Windows tray app that shows a clickable banner when a Claude Code session needs attention. Clicking the banner returns you to the originating terminal. On macOS, permission banners also show what Claude wants to do and let you allow or deny the action directly.

It can also deliver the same attention alerts to an iPhone through an installable web app. This route uses standards-based iOS Web Push, so neither the developer nor the user needs a paid Apple Developer account.

<img width="396" height="120" alt="SCR-20260630-odvo" src="https://github.com/user-attachments/assets/2ab0930d-0e71-4d00-861f-4e2799fd3d37" />

<img width="620" height="684" alt="SCR-20260630-ocfw" src="https://github.com/user-attachments/assets/bb149b30-044e-4c86-9b33-d460bd752395" />

<img width="368" height="800" alt="obraz" src="https://github.com/user-attachments/assets/1bc82bfc-74e6-456c-98b4-a092c3e2c447" />

<img width="368" height="800" alt="obraz" src="https://github.com/user-attachments/assets/9f4127f5-b2e0-4f54-b296-ec4b7ef3a6df" />

<img width="368" height="800" alt="obraz" src="https://github.com/user-attachments/assets/d84431a6-141c-46ba-b1af-4e234c3d09eb" />


## Requirements

- macOS 13 or newer, or Windows 10/11
- Claude Code with hook support
- Terminal.app on macOS, or a Windows console host
- iOS 16.4 or newer for optional iPhone notifications

## Build and run

### macOS

```bash
chmod +x scripts/build-app.sh
./scripts/build-app.sh
open dist/CCNotify.app
```

### Windows

From PowerShell with the .NET 8 SDK installed:

```powershell
dotnet run --project Windows/CCNotify/CCNotify.csproj
```

Use the tray icon to install the Claude Code hook and optionally enable launch at login. The Windows app supports Windows Terminal, PowerShell, Command Prompt, and other console hosts; it records the originating foreground window when the hook runs and restores it when the banner is clicked.

To produce a self-contained installer and portable zip that do not require .NET on the destination PC, install [Inno Setup 6.3 or newer](https://jrsoftware.org/isinfo.php), then run:

```powershell
.\scripts\build-windows.ps1                 # x64
.\scripts\build-windows.ps1 -Runtime win-arm64
```

The installer is written to `dist/CCNotify-0.2.0-win-x64-Setup.exe` (or `win-arm64`) and the portable archive to `dist/CCNotify-win-x64.zip`. The installer performs a per-user installation without an administrator prompt, connects the Claude Code hook, creates Start Menu and uninstall entries, and can launch CCNotify at sign-in. Use `-SkipInstaller` to build only the portable zip.

Release workflow artifacts contain only the self-contained installer to avoid
shipping a second copy of the bundled .NET runtime. Local builds still create the
portable zip unless `-SkipPortable` is passed.

The portable archive must be extracted to a permanent location before installing its hook, because the hook stores the executable's absolute path.

The `Windows installer` GitHub Actions workflow builds both architectures on version tags and can also be started manually. Its release artifacts contain the installers only.

The generated installer is unsigned. Before public distribution, Authenticode-sign `CCNotify.exe` and the finished Setup executable with a trusted code-signing certificate to avoid Microsoft Defender SmartScreen warnings.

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
4. Open **Settings…** to configure actionable permission banners, hooks, mobile notifications, and launch behavior.

The first real notification may cause macOS to ask whether CCNotify can control Terminal. Allow it so clicking a banner can select the correct tab.

The hook can also be managed from the command line:

```bash
/Applications/CCNotify.app/Contents/MacOS/CCNotify --install-hook
/Applications/CCNotify.app/Contents/MacOS/CCNotify --uninstall-hook
```

On Windows, run the equivalent commands from the extracted app directory:

```powershell
.\CCNotify.exe --install-hook
.\CCNotify.exe --uninstall-hook
```

On macOS, CCNotify adds `permission_prompt` and `idle_prompt` notification handlers to `~/.claude/settings.json`. In **Settings…**, you can optionally enable actionable permission banners; this replaces the permission notification with a synchronous `PermissionRequest` handler so requests can be allowed or denied from CCNotify. On Windows, CCNotify currently uses notification handlers only. Existing settings and hooks are preserved. A backup is created as `settings.json.ccnotify-backup` before the first change.

## WSL (Claude Code inside WSL)

The Windows installer can configure all installed WSL distributions automatically.
Leave **Configure CCNotify for installed WSL distributions** selected in the setup
wizard. You can also configure WSL later from **Settings…** or the tray menu.

The hook in each distribution calls the Windows `CCNotify.exe` directly through
WSL interop. No Python dependency or manually launched Linux script is required.
Existing Claude Code settings and hooks are preserved, and uninstalling CCNotify
removes only its own WSL handlers.

This requires an existing WSL distribution with interop enabled (the default).
The scripts under `Linux/` remain available only as a manual fallback for older
CCNotify releases.

## iPhone notifications

1. Open the deployed CCNotify companion in Safari on the iPhone.
2. Use **Share → Add to Home Screen**, then open it from the new icon.
3. Choose **Enable notifications**. The companion displays a one-time code.
4. On the desktop, open **CCNotify → Settings… → Mobile notifications**, enter the code, and choose **Pair Phone**.

After pairing, CCNotify waits until the computer has been idle for 15 seconds before forwarding an alert. This avoids buzzing the phone while you are already at the computer. The relay receives only the project name, generic event type, message, and timestamp—never a transcript, prompt, source file, or Claude credential. On Windows, the relay token is protected with DPAPI for the current user.

The iPhone companion also acts as an inbox for active alerts. It refreshes while open and removes an alert after its desktop banner is handled or the originating Terminal tab becomes active. Alert records expire automatically after 24 hours. Pairings created before the inbox feature must be paired once more so the PWA can receive its read-only inbox credential.

## Web companion development

The companion and relay live in `web/` and are designed for Vercel with an Upstash Redis integration.

```bash
cd web
npm install
npm run setup:env
npm run dev
```

For production, configure `NEXT_PUBLIC_VAPID_PUBLIC_KEY`, `VAPID_PRIVATE_KEY`, `VAPID_SUBJECT`, and `RELAY_ENCRYPTION_KEY`. The Vercel Upstash integration supplies `KV_REST_API_URL` and `KV_REST_API_TOKEN`; direct Upstash deployments can instead use `UPSTASH_REDIS_REST_URL` and `UPSTASH_REDIS_REST_TOKEN`. The local setup script creates development-only VAPID and encryption keys without replacing Redis variables; `.env.local` is intentionally ignored by Git.

## Development

```bash
swift test
swift build
dotnet run --project Windows/CCNotify.Core.Tests/CCNotify.Core.Tests.csproj
python3 -m unittest discover -s Linux/tests -p 'test_*.py'   # WSL bridge
```
