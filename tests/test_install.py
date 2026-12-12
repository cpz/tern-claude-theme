import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]


class InstallerTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.sandbox = Path(temp.name)
        self.home = self.sandbox / "Home é"
        self.home.mkdir()
        self.appdata = self.home / "Roaming"
        self.env = os.environ.copy()
        for key in ("TERN_CONFIG_DIR", "XDG_CONFIG_HOME", "PI_CONFIG_DIR", "PI_CODING_AGENT_DIR", "OMP_PROFILE", "PI_PROFILE"):
            self.env.pop(key, None)
        self.env.update(HOME=str(self.home), USERPROFILE=str(self.home), APPDATA=str(self.appdata), PATH="", PYTHONUTF8="1")

    def run_installer(self, *args, check=True):
        proc = subprocess.run(
            [sys.executable, str(ROOT / "install.py"), *args], cwd=self.sandbox, env=self.env,
            capture_output=True, encoding="utf-8", timeout=10,
        )
        if check:
            self.assertEqual(proc.returncode, 0, proc.stderr)
        return proc

    def test_native_default_locations_for_fresh_install(self):
        self.run_installer("--workspace", "Chat")
        if sys.platform == "win32":
            config = self.appdata / "Tern"
        elif sys.platform == "darwin":
            config = self.home / "Library" / "Application Support" / "Tern"
        else:
            config = self.home / ".config" / "tern"
        settings = json.loads((config / "settings.json").read_text(encoding="utf-8"))
        self.assertEqual((settings["theme_light"], settings["theme_dark"]), ("claude-chat", "claude-chat-dark"))
        self.assertEqual((settings["layout"], settings["tabs"], settings["surface_chat"]), ("Rail", "Vertical", "Reader"))
        for name in ("claude-code.css", "claude-code-dark.css", "claude-chat.css", "claude-chat-dark.css"):
            self.assertEqual((config / "themes" / name).read_bytes(), (ROOT / "themes" / name).read_bytes())
        for name in ("plugin.toml", "host.luau", "window.luau", "rail.luau", "chat.luau", "sessions.luau", "chapters.luau"):
            self.assertEqual((config / "plugins/claude-projects" / name).read_bytes(), (ROOT / "tern-projects" / name).read_bytes())
        for name in ("effort", "session", "plan", "plus", "queue"):
            extension = self.home / f".omp/agent/extensions/tern-claude-{name}.ts"
            self.assertEqual(extension.read_bytes(), (ROOT / f"claude-{name}.ts").read_bytes())

    def test_overrides_preserve_settings_and_do_not_duplicate_widgets_on_upgrade(self):
        config = self.sandbox / "Tern work é"
        config.mkdir()
        agent = self.sandbox / "omp work é"
        wrong_config = self.sandbox / "wrong config"
        wrong_agent = self.sandbox / "wrong agent"
        self.env.update(TERN_CONFIG_DIR=str(wrong_config), PI_CODING_AGENT_DIR=str(wrong_agent))
        settings_file = config / "settings.json"
        native = {"id": "native/files"}
        add_project = {"id": "claude-projects/new", "label": "Custom"}
        original = {"theme": "System", "keybinds": {"新": "custom"}, "widgets": [native, add_project]}
        settings_file.write_text(json.dumps(original, ensure_ascii=False), encoding="utf-8-sig")
        args = ("--config-dir", str(config), "--omp-agent-dir", str(agent))
        self.run_installer(*args, "--workspace", "Chat")
        self.run_installer(*args, "--workspace", "Code")
        self.run_installer(*args, "--workspace", "Code")
        settings = json.loads(settings_file.read_text(encoding="utf-8"))
        self.assertEqual(settings["theme_light"], "claude-code")
        self.assertEqual(settings["theme_dark"], "claude-code-dark")
        self.assertEqual(settings["theme"], original["theme"])
        self.assertEqual(settings["keybinds"], original["keybinds"])
        self.assertEqual(settings["widgets"], [
            {"id": "claude-projects/widget-bar"}, {"id": "claude-projects/sessions"},
            {"id": "claude-projects/session-rail"}, native, add_project,
        ])
        self.assertTrue((agent / "extensions/tern-claude-effort.ts").is_file())
        self.assertFalse(wrong_config.exists())
        self.assertFalse(wrong_agent.exists())

    def test_changing_workspace_keeps_transcript_view_including_omitted_defaults(self):
        config = self.sandbox / "Tern"
        self.env["TERN_CONFIG_DIR"] = str(config)
        self.run_installer()
        path = config / "settings.json"
        settings = json.loads(path.read_text(encoding="utf-8"))
        settings.pop("surface_fold_thinking")
        self.assertEqual(settings["unfocused_dim"], 0)
        settings["unfocused_dim"] = 12
        settings["surface_fold_work"] = False
        path.write_text(json.dumps(settings), encoding="utf-8")
        self.run_installer("--workspace", "Chat")
        changed = json.loads(path.read_text(encoding="utf-8"))
        self.assertFalse(changed["surface_fold_work"])
        self.assertEqual(changed["unfocused_dim"], 12)
        self.assertNotIn("surface_fold_thinking", changed)

    def test_environment_overrides(self):
        config = self.sandbox / "Tern env"
        agent = self.sandbox / "omp env"
        self.env.update(TERN_CONFIG_DIR=str(config), PI_CONFIG_DIR=agent.name)
        self.run_installer()
        self.assertTrue((config / "settings.json").is_file())
        self.assertTrue((self.home / agent.name / "agent/extensions/tern-claude-effort.ts").is_file())
        self.env["PI_CODING_AGENT_DIR"] = str(agent)
        self.run_installer()
        self.assertTrue((agent / "extensions/tern-claude-effort.ts").is_file())

    @unittest.skipUnless(sys.platform == "linux", "Linux honors XDG_CONFIG_HOME")
    def test_linux_xdg_default(self):
        xdg = self.sandbox / "custom xdg"
        self.env["XDG_CONFIG_HOME"] = str(xdg)
        self.run_installer()
        self.assertTrue((xdg / "tern/settings.json").is_file())
        self.assertFalse((self.home / ".config/tern").exists())

    def test_malformed_settings_are_left_untouched(self):
        config = self.sandbox / "bad profile"
        config.mkdir()
        self.env["TERN_CONFIG_DIR"] = str(config)
        settings = config / "settings.json"
        for original in (b'{"tabs":', b'[]', b'{"widgets":{}}'):
            with self.subTest(original=original):
                settings.write_bytes(original)
                result = self.run_installer(check=False)
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(settings.read_bytes(), original)
                self.assertFalse((config / "themes").exists())
                self.assertFalse((self.home / ".omp").exists())


if __name__ == "__main__":
    unittest.main()
