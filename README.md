# CCNotify

CCNotify is a native macOS menu bar app that shows a clickable banner when a Claude Code session in Terminal.app needs attention. Clicking the banner selects the exact Terminal window and tab using its TTY.

It can also deliver the same attention alerts to an iPhone through an installable web app. This route uses standards-based iOS Web Push, so neither the developer nor the user needs a paid Apple Developer account.

## Requirements

- macOS 13 or newer
- Claude Code with hook support
- System Terminal.app
- iOS 16.4 or newer for optional iPhone notifications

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

## iPhone notifications

1. Open the deployed CCNotify companion in Safari on the iPhone.
2. Use **Share → Add to Home Screen**, then open it from the new icon.
3. Choose **Enable notifications**. The companion displays a one-time code.
4. On the Mac, open **CCNotify → Helper… → Mobile notifications**, enter the code, and choose **Pair iPhone**.

After pairing, CCNotify waits until the Mac has been idle for 15 seconds before forwarding an alert. This avoids buzzing the phone while you are already working at the Mac. The relay receives only the project name, generic event type, message, and timestamp—never a transcript, prompt, source file, or Claude credential.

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
```
