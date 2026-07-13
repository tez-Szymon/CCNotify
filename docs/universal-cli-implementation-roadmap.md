# Universal CLI notifications — implementation roadmap

This roadmap turns `universal-cli-notifications-plan.md` into incremental,
reviewable implementation units. The provider contract is shared; Swift and C#
remain native implementations of that contract.

## Architectural rules

1. `docs/event-schema-v1.json` is the transport source of truth for every OS.
2. Provider identifiers are open strings, while normalized event types remain the
   closed v1 set: `needs_action`, `completed`, `failed`, and `status`.
3. A provider is added through one adapter registered in the platform registry.
   UI and ingress code must not switch on individual CLI names.
4. Adapters whitelist native payload fields and never forward prompts, responses,
   commands, file names, transcripts, or raw provider errors.
5. Install, repair, and uninstall are idempotent. They preserve third-party
   configuration, write atomically, and use an ownership marker.
6. Hooks always fail open and remain silent, except where a provider protocol
   explicitly requires a JSON response.
7. Capability level is visible and truthful. Codex remains `Completion only`
   until its external notify command officially exposes action events.

## Stage 1 — shared contract and macOS

Completed on `feature/universal-cli`:

- `3096a74` — AgentEvent v1, JSON Schema, and normalized golden fixtures;
- `f52263a` — macOS provider registry, shared ingress, generic setup UI;
- `038de39` — rich Claude Code adapter;
- `b2bd08a` — OpenCode managed plugin adapter;
- `1683768` — Gemini CLI command-hook adapter;
- `99726c9` — Codex completion adapter with existing-notify forwarding.

Exit criteria:

- debug tests and release build pass;
- all provider payloads normalize without content fields;
- existing config survives install/repair/uninstall;
- legacy Claude hooks without `--provider` still work.

## Stage 2 — Windows native app

Implemented in the planned commit order:

- `6ea4a2d` — C# AgentEvent v1 parity and normalized fixture decoding;
- `e8d7ff1` — provider registry, neutral named-pipe ingress, and generic UI;
- `4bdc0c0` — rich Claude Code lifecycle adapter;
- `0588498` — managed OpenCode plugin adapter;
- `4204cb2` — Gemini CLI command-hook adapter;
- `a70a12b` — Codex completion adapter with previous-notify forwarding.

Implementation units:

1. **Windows core parity**
   - add the C# `AgentEvent` v1 model and enums/value objects;
   - decode every normalized fixture from `docs/fixtures/normalized`;
   - keep a temporary compatibility decoder for the old Claude `HookEvent`.
2. **Windows provider base**
   - introduce `IProviderAdapter`, descriptor, capabilities, and registry;
   - generalize named-pipe ingress to provider-neutral `AgentEvent`;
   - enforce payload size and per-user pipe ACL;
   - make Helper and tray status enumerate registry descriptors.
3. **Claude Code adapter**
   - install `PermissionRequest`, `Stop`, and `StopFailure` hooks;
   - preserve legacy notification input during migration;
   - run the same raw Claude fixtures as Swift.
4. **OpenCode adapter**
   - install a managed global plugin under the Windows config root;
   - emit only the whitelisted mini-payload to `CCNotify.exe`;
   - preserve unrelated plugins.
5. **Gemini CLI adapter**
   - install `Notification`, `AfterAgent`, and `SessionEnd` command hooks;
   - always return `{}` and exit zero;
   - preserve unrelated JSON settings and hooks.
6. **Codex adapter**
   - install stable top-level `notify` as `Completion only`;
   - forward any previous notify command and restore it on uninstall;
   - do not infer approval events from logs or terminal output.
7. **Windows routing verification**
   - keep captured `HWND` in the neutral target object;
   - report `window` vs `application` confidence;
   - smoke-test Windows Terminal, PowerShell, Command Prompt, and an IDE terminal.

Each provider item above is a separate commit.

The code-level routing contract and captured `HWND` are covered. A signed build
still needs live smoke verification on Windows Terminal, PowerShell, Command
Prompt, and an IDE terminal before release.

## Stage 3 — WSL bridge

WSL remains an adapter environment, not a third desktop application:

- `9fade71` — provider-neutral, metadata-aware, fail-open bridge registry;
- `4295f66` — rich Claude Code WSL adapter;
- `7eead33` — managed OpenCode WSL plugin;
- `2484471` — Gemini CLI WSL hooks and required JSON response;
- `592362c` — Codex WSL notify with previous-command forwarding;
- `3228d47` — provider detection, interop checks, and per-distribution status.

1. **Generic bridge base**
   - add `--provider`, distribution, Linux cwd, `WT_SESSION`, and source metadata;
   - call the Windows executable through interop with a 250 ms normal-path budget;
   - always exit zero and never write to stdout;
   - keep one bridge implementation shared by all providers.
2. **Claude Code in WSL** — provider-specific settings mutation and fixtures.
3. **OpenCode in WSL** — managed plugin using the same bridge.
4. **Gemini CLI in WSL** — command hooks returning `{}`.
5. **Codex in WSL** — stable notify with previous-command forwarding.
6. **Distribution orchestration**
   - detect providers independently in every selected distribution;
   - show install/repair status per provider and distribution;
   - test Ubuntu and Debian, including paths with spaces and disabled interop.

The generic bridge is one commit; every provider integration is a separate
commit. Windows owns notification UI, routing, policy, inbox, and mobile relay.

Configuration transforms and bridge generation are covered by cross-platform
tests. Ubuntu and Debian smoke tests remain a release gate because this branch
was built on macOS without a live WSL host.

## Stage 4 — policy, routing, and inbox

After platform/provider parity:

1. add the shared dedupe and notification policy engine;
2. implement a bounded persistent inbox with unread/resolved state;
3. extend macOS routing to iTerm2 and expose routing confidence;
4. expose the same confidence vocabulary in Windows;
5. add provider/OS contract tests to CI;
6. update packaging, signing, migration, repair, and privacy documentation.

## Definition of done for each adapter

- detection and capability reporting are accurate;
- install twice produces one managed integration;
- repair updates the executable path;
- uninstall removes only owned entries;
- malformed config is rejected without mutation;
- raw fixture normalizes to schema v1;
- content-bearing raw fields do not appear in the normalized event;
- missing desktop app or IPC failure never changes the CLI exit result;
- paths with spaces and quotes are covered by tests.
