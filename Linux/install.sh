#!/usr/bin/env bash
# Installer for the CCNotify WSL -> Windows bridge.
#
# Installs a small hook shim into ~/.local/bin and registers it in the Linux
# ~/.claude/settings.json so Claude Code running inside WSL forwards Notification
# events to the Windows CCNotify.exe (which must be installed and running).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SHIM_SRC="$SCRIPT_DIR/ccnotify-wsl-hook"
PY="$SCRIPT_DIR/hook_settings.py"
SHIM_DEST="$HOME/.local/bin/ccnotify-wsl-hook"
SETTINGS="${CCNOTIFY_SETTINGS:-$HOME/.claude/settings.json}"
CFG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/ccnotify"
EXE_OVERRIDE=""

die()  { echo "Error: $*" >&2; exit 1; }
note() { echo "$*"; }
have() { command -v "$1" >/dev/null 2>&1; }

require_tools() {
  have python3 || die "python3 is required (to merge settings.json). Install: sudo apt install python3"
}

check_wsl() {
  grep -qiE 'microsoft|wsl' /proc/version 2>/dev/null \
    || echo "Warning: this does not look like WSL; the bridge only works inside WSL with access to Windows." >&2
  [ -e /proc/sys/fs/binfmt_misc/WSLInterop ] \
    || echo "Warning: WSL interop appears to be disabled; launching .exe from WSL may not work." >&2
}

# Echo a unix path for an input that may be a unix or Windows path; empty on failure.
to_unix_path() {
  local p="$1"
  if [ -e "$p" ]; then printf '%s' "$p"; return 0; fi
  wslpath -u "$p" 2>/dev/null || true
}

win_localappdata() {
  have cmd.exe || return 1
  local p
  p="$(cmd.exe /c 'echo %LOCALAPPDATA%' 2>/dev/null | tr -d '\r')" || return 1
  [ -n "$p" ] || return 1
  wslpath -u "$p" 2>/dev/null
}

# Read the install directory recorded by the Inno Setup installer in the registry.
reg_install_location() {
  have reg.exe || return 1
  local key='HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\{41D5D289-4338-41F8-B1B5-91AE3E6DA451}_is1'
  local out winpath
  out="$(reg.exe query "$key" /v InstallLocation 2>/dev/null | tr -d '\r')" || return 1
  winpath="$(printf '%s\n' "$out" | sed -n 's/.*REG_SZ[[:space:]]\{1,\}//p' | head -n1)"
  winpath="${winpath%\\}"
  [ -n "$winpath" ] || return 1
  wslpath -u "$winpath" 2>/dev/null
}

# Resolve CCNotify.exe: explicit flag, env var, registry, default location, then PATH.
find_exe() {
  local c
  if [ -n "$EXE_OVERRIDE" ]; then
    c="$(to_unix_path "$EXE_OVERRIDE")"
    [ -n "$c" ] && [ -f "$c" ] && { printf '%s' "$c"; return 0; }
    return 1
  fi
  if [ -n "${CCNOTIFY_WINDOWS_EXE:-}" ] && [ -f "${CCNOTIFY_WINDOWS_EXE}" ]; then
    printf '%s' "$CCNOTIFY_WINDOWS_EXE"; return 0
  fi
  local loc; loc="$(reg_install_location || true)"
  [ -n "$loc" ] && [ -f "$loc/CCNotify.exe" ] && { printf '%s' "$loc/CCNotify.exe"; return 0; }
  local lad; lad="$(win_localappdata || true)"
  [ -n "$lad" ] && [ -f "$lad/Programs/CCNotify/CCNotify.exe" ] \
    && { printf '%s' "$lad/Programs/CCNotify/CCNotify.exe"; return 0; }
  local onpath; onpath="$(command -v CCNotify.exe 2>/dev/null || true)"
  [ -n "$onpath" ] && { printf '%s' "$onpath"; return 0; }
  return 1
}

do_install() {
  require_tools
  check_wsl
  [ -f "$SHIM_SRC" ] || die "Missing shim file: $SHIM_SRC"
  [ -f "$PY" ]       || die "Missing hook_settings.py: $PY"

  local exe
  exe="$(find_exe || true)"
  [ -n "$exe" ] || die "Could not find CCNotify.exe. Pass it explicitly:
  $0 install --exe '/mnt/c/Users/<user>/AppData/Local/Programs/CCNotify/CCNotify.exe'"
  note "CCNotify.exe: $exe"

  mkdir -p "$(dirname "$SHIM_DEST")" "$CFG_DIR"
  install -m 0755 "$SHIM_SRC" "$SHIM_DEST"
  printf '%s\n' "$exe" > "$CFG_DIR/exe-path"

  python3 "$PY" install --command "$SHIM_DEST" --settings "$SETTINGS"
  note "Hook installed in: $SETTINGS (matchers: permission_prompt, idle_prompt)"
  note "Shim:              $SHIM_DEST"
  note ""
  note "Done. Make sure the CCNotify app is running on Windows (ideally via Launch at Login),"
  note "then test the bridge:  $0 test"
}

do_uninstall() {
  require_tools
  if [ -f "$SETTINGS" ]; then
    python3 "$PY" uninstall --settings "$SETTINGS"
    note "Removed hook from: $SETTINGS"
  fi
  [ -f "$SHIM_DEST" ]        && { rm -f "$SHIM_DEST"; note "Removed shim: $SHIM_DEST"; }
  [ -f "$CFG_DIR/exe-path" ] && rm -f "$CFG_DIR/exe-path"
  note "Uninstall complete."
}

do_status() {
  echo "WSL interop:    $([ -e /proc/sys/fs/binfmt_misc/WSLInterop ] && echo enabled || echo disabled)"
  echo "python3:        $(have python3 && python3 --version 2>&1 || echo missing)"
  local exe; exe="$(find_exe || true)"
  echo "CCNotify.exe:   ${exe:-NOT FOUND}"
  echo "Shim:           $([ -x "$SHIM_DEST" ] && echo "$SHIM_DEST" || echo missing)"
  [ -f "$CFG_DIR/exe-path" ] && echo "Recorded path:  $(head -n1 "$CFG_DIR/exe-path")"
  if have python3 && python3 "$PY" is-installed --settings "$SETTINGS" >/dev/null 2>&1; then
    echo "Hook in settings: installed ($SETTINGS)"
  else
    echo "Hook in settings: not installed ($SETTINGS)"
  fi
}

do_test() {
  [ -x "$SHIM_DEST" ] || die "Shim is not installed. Run first: $0 install"
  note "Sending a test payload through the shim..."
  printf '{"session_id":"ccnotify-wsl-test","cwd":"%s","notification_type":"permission_prompt","message":"CCNotify WSL bridge test."}' "$PWD" \
    | "$SHIM_DEST"
  note "Sent. To see the banner, move focus away from the terminal to another Windows window"
  note "(the banner is intentionally suppressed while you are looking at the terminal)."
}

usage() {
  cat <<EOF
CCNotify - WSL -> Windows bridge

Usage: $0 <command> [--exe PATH]

Commands:
  install      Install the shim and the hook in ~/.claude/settings.json (default)
  uninstall    Remove the hook and the shim
  status       Show the detected configuration
  test         Send a test payload through the bridge

Options:
  --exe PATH   Explicit path to CCNotify.exe (Windows or /mnt/c/... form)

Environment:
  CCNOTIFY_WINDOWS_EXE   Override exe detection (also honored by the shim at runtime)
  CCNOTIFY_SETTINGS      Path to settings.json (default ~/.claude/settings.json)
EOF
}

CMD="${1:-install}"
[ $# -gt 0 ] && shift || true
while [ $# -gt 0 ]; do
  case "$1" in
    --exe)   EXE_OVERRIDE="${2:-}"; shift 2 ;;
    --exe=*) EXE_OVERRIDE="${1#*=}"; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "Unknown argument: $1 (use --help)" ;;
  esac
done

case "$CMD" in
  install)        do_install ;;
  uninstall)      do_uninstall ;;
  status)         do_status ;;
  test)           do_test ;;
  help|-h|--help) usage ;;
  *) die "Unknown command: $CMD (use --help)" ;;
esac
