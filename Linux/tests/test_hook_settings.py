#!/usr/bin/env python3
"""Tests for the WSL hook settings merge, mirroring the macOS/Windows suites."""
import json
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import hook_settings as hs  # noqa: E402


def clone(obj):
    return json.loads(json.dumps(obj))


class HookSettingsTests(unittest.TestCase):
    def test_install_preserves_existing_hooks_and_adds_both(self):
        existing = {
            "hooks": {
                "PostToolUse": [
                    {"matcher": "Edit", "hooks": [{"type": "command", "command": "lint"}]}
                ]
            },
            "theme": "dark",
        }
        root = hs.install(clone(existing), "/home/u/.local/bin/ccnotify-wsl-hook")
        self.assertTrue(hs.is_installed(root))
        self.assertEqual(root["theme"], "dark")
        self.assertIn("PostToolUse", root["hooks"])
        self.assertEqual(len(root["hooks"]["Notification"]), 2)

    def test_install_is_idempotent_and_uninstall_clears(self):
        first = hs.install({}, "/one/ccnotify-wsl-hook")
        second = hs.install(clone(first), "/two/ccnotify-wsl-hook")
        groups = second["hooks"]["Notification"]
        self.assertEqual(len(groups), 2)
        self.assertTrue(all(len(g["hooks"]) == 1 for g in groups))

        removed = hs.uninstall(clone(second))
        self.assertFalse(hs.is_installed(removed))

    def test_uninstall_preserves_foreign_handlers(self):
        root = {
            "hooks": {
                "Notification": [
                    {
                        "matcher": "permission_prompt",
                        "hooks": [{"type": "command", "command": "other"}],
                    }
                ]
            }
        }
        installed = hs.install(clone(root), "/x/ccnotify-wsl-hook")
        prompt = next(
            g for g in installed["hooks"]["Notification"] if g["matcher"] == "permission_prompt"
        )
        self.assertEqual(len(prompt["hooks"]), 2)

        removed = hs.uninstall(installed)
        self.assertFalse(hs.is_installed(removed))
        prompt = next(
            g for g in removed["hooks"]["Notification"] if g["matcher"] == "permission_prompt"
        )
        self.assertEqual(len(prompt["hooks"]), 1)
        self.assertEqual(prompt["hooks"][0]["command"], "other")

    def test_file_roundtrip_with_backup(self):
        with tempfile.TemporaryDirectory() as directory:
            path = os.path.join(directory, "settings.json")
            with open(path, "w", encoding="utf-8") as fh:
                json.dump({"theme": "dark"}, fh)

            hs.write_root(path, hs.install(hs.read_root(path, strict=True), "/s/ccnotify-wsl-hook"))
            self.assertTrue(os.path.exists(path + hs.BACKUP_SUFFIX))

            root = hs.read_root(path, strict=True)
            self.assertTrue(hs.is_installed(root))
            self.assertEqual(root["theme"], "dark")

            hs.write_root(path, hs.uninstall(hs.read_root(path, strict=True)))
            self.assertFalse(hs.is_installed(hs.read_root(path, strict=True)))

    def test_is_installed_false_on_empty_or_missing(self):
        self.assertFalse(hs.is_installed({}))
        self.assertFalse(hs.is_installed({"hooks": {}}))


if __name__ == "__main__":
    unittest.main()
