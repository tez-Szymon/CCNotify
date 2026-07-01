#!/usr/bin/env python3
"""Manage the CCNotify WSL bridge hook inside a Linux ~/.claude/settings.json.

A faithful port of the macOS/Windows HookSettings logic: merges a Notification
hook for the `permission_prompt` and `idle_prompt` matchers, preserves existing
settings and hooks, is idempotent, and writes atomically with a one-time backup.
Unlike the desktop versions, `command` points at the WSL bridge shim rather than
the app binary, and the marker is `ccnotify-wsl` so detection stays independent
of any macOS (`ccnotify`) or Windows (`ccnotify-windows`) entries.
"""
from __future__ import annotations

import argparse
import json
import os
import sys
import tempfile

MARKER = "ccnotify-wsl"
MATCHERS = ("permission_prompt", "idle_prompt")
DEFAULT_SETTINGS = os.path.expanduser("~/.claude/settings.json")
BACKUP_SUFFIX = ".ccnotify-backup"


def is_ours(handler):
    args = handler.get("args") if isinstance(handler, dict) else None
    return isinstance(args, list) and MARKER in args


def make_handler(command):
    return {
        "type": "command",
        "command": command,
        "args": ["--hook", "--source", MARKER],
        "timeout": 10,
    }


def install(root, command):
    hooks = root.get("hooks")
    if not isinstance(hooks, dict):
        hooks = {}
    groups = hooks.get("Notification")
    if not isinstance(groups, list):
        groups = []

    for matcher in MATCHERS:
        group = next(
            (g for g in groups if isinstance(g, dict) and g.get("matcher") == matcher),
            None,
        )
        if group is None:
            group = {"matcher": matcher, "hooks": []}
            groups.append(group)
        handlers = group.get("hooks")
        if not isinstance(handlers, list):
            handlers = []
        if not any(is_ours(h) for h in handlers if isinstance(h, dict)):
            handlers.append(make_handler(command))
        group["hooks"] = handlers

    hooks["Notification"] = groups
    root["hooks"] = hooks
    return root


def uninstall(root):
    hooks = root.get("hooks")
    if not isinstance(hooks, dict):
        return root
    groups = hooks.get("Notification")
    if not isinstance(groups, list):
        return root

    kept = []
    for group in groups:
        if not isinstance(group, dict):
            kept.append(group)
            continue
        handlers = group.get("hooks")
        if isinstance(handlers, list):
            handlers = [h for h in handlers if not (isinstance(h, dict) and is_ours(h))]
            group["hooks"] = handlers
            if not handlers:
                continue  # drop a group that only held our handler
        kept.append(group)

    if kept:
        hooks["Notification"] = kept
    else:
        hooks.pop("Notification", None)
    if hooks:
        root["hooks"] = hooks
    else:
        root.pop("hooks", None)
    return root


def is_installed(root):
    hooks = root.get("hooks") if isinstance(root, dict) else None
    groups = hooks.get("Notification") if isinstance(hooks, dict) else None
    if not isinstance(groups, list):
        return False
    for matcher in MATCHERS:
        present = any(
            isinstance(g, dict)
            and g.get("matcher") == matcher
            and isinstance(g.get("hooks"), list)
            and any(is_ours(h) for h in g["hooks"] if isinstance(h, dict))
            for g in groups
        )
        if not present:
            return False
    return True


def read_root(path, strict):
    try:
        with open(path, "r", encoding="utf-8") as fh:
            text = fh.read()
    except FileNotFoundError:
        return {}
    if not text.strip():
        return {}
    try:
        data = json.loads(text)
    except json.JSONDecodeError:
        if strict:
            raise SystemExit(f"{path} does not contain valid JSON.")
        return None
    if not isinstance(data, dict):
        if strict:
            raise SystemExit(f"{path} does not contain a JSON object.")
        return None
    return data


def write_root(path, root):
    directory = os.path.dirname(path) or "."
    os.makedirs(directory, exist_ok=True)
    backup = path + BACKUP_SUFFIX
    if os.path.exists(path) and not os.path.exists(backup):
        with open(path, "r", encoding="utf-8") as src:
            existing = src.read()
        with open(backup, "w", encoding="utf-8") as dst:
            dst.write(existing)
    payload = json.dumps(root, indent=2, ensure_ascii=False) + "\n"
    fd, tmp = tempfile.mkstemp(dir=directory, prefix=".settings-", suffix=".tmp")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(payload)
        os.replace(tmp, path)
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)


def main(argv=None):
    parser = argparse.ArgumentParser(description="Manage the CCNotify WSL hook in settings.json")
    # dest is "action" (not "command") so it does not collide with the install --command option.
    sub = parser.add_subparsers(dest="action", required=True)

    p_install = sub.add_parser("install")
    p_install.add_argument("--command", required=True, help="Hook command (path to the bridge shim)")
    p_install.add_argument("--settings", default=DEFAULT_SETTINGS)

    p_uninstall = sub.add_parser("uninstall")
    p_uninstall.add_argument("--settings", default=DEFAULT_SETTINGS)

    p_check = sub.add_parser("is-installed")
    p_check.add_argument("--settings", default=DEFAULT_SETTINGS)

    args = parser.parse_args(argv)

    if args.action == "install":
        write_root(args.settings, install(read_root(args.settings, strict=True), args.command))
        return 0
    if args.action == "uninstall":
        write_root(args.settings, uninstall(read_root(args.settings, strict=True)))
        return 0
    if args.action == "is-installed":
        root = read_root(args.settings, strict=False)
        return 0 if (root is not None and is_installed(root)) else 1
    return 2


if __name__ == "__main__":
    sys.exit(main())
