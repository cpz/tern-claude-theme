#!/usr/bin/env python3
import argparse
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path


ROOT = Path(__file__).resolve().parent
THEMES = ("claude-code", "claude-code-dark", "claude-chat", "claude-chat-dark")
WIDGETS = ("claude-projects/new", "claude-projects/widget-bar", "claude-projects/sessions", "claude-projects/session-rail")
MODULES = ("host.luau", "window.luau", "rail.luau", "chat.luau", "sessions.luau", "chapters.luau", "plugin.toml")
EXTENSIONS = ("effort", "session", "plan", "plus", "queue")


def tern_config_dir():
    if override := os.environ.get("TERN_CONFIG_DIR"):
        return Path(override)
    if sys.platform == "win32":
        return Path(os.environ.get("APPDATA") or Path.home() / "AppData/Roaming") / "Tern"
    if sys.platform == "darwin":
        return Path.home() / "Library/Application Support/Tern"
    return Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config") / "tern"


def omp_agent_dir():
    if omp := shutil.which("omp"):
        try:
            output = subprocess.run(
                [omp, "config", "path"], capture_output=True, check=True, encoding="utf-8", timeout=15
            ).stdout.rstrip("\r\n")
            if output and "\n" not in output and Path(output).is_absolute():
                return Path(output)
        except (OSError, ValueError, subprocess.SubprocessError) as error:
            raise ValueError(f"Could not resolve `omp config path`: {error}. Use --omp-agent-dir.") from error
        raise ValueError("`omp config path` did not return an absolute directory. Use --omp-agent-dir.")

    # Tern can run its managed omp even when the current shell has no omp on PATH.
    profile = os.environ.get("OMP_PROFILE", os.environ.get("PI_PROFILE", "")).strip()
    if profile not in ("", "default"):
        raise ValueError("For a named omp profile, put omp on PATH or pass --omp-agent-dir.")
    if override := os.environ.get("PI_CODING_AGENT_DIR"):
        return Path(override)
    return Path.home() / (os.environ.get("PI_CONFIG_DIR") or ".omp") / "agent"


def copy_files(source, destination, names):
    destination.mkdir(parents=True, exist_ok=True)
    for name in names:
        shutil.copyfile(source / name, destination / name)


def install(config, agent, workspace):
    settings_file = (config / "settings.json").resolve()
    try:
        settings = json.loads(settings_file.read_text(encoding="utf-8-sig"))
    except FileNotFoundError:
        settings = {}
    if not isinstance(settings, dict):
        raise ValueError(f"Expected a JSON object in {settings_file}.")
    widgets = settings.get("widgets")
    if widgets is None:
        widgets = []
    if not isinstance(widgets, list):
        raise ValueError(f"Expected a widgets list in {settings_file}.")

    theme = f"claude-{workspace.lower()}"
    preset = {
        "theme_light": theme,
        "theme_dark": f"{theme}-dark",
        "layout": "Rail",
        "tabs": "Vertical",
        "surface_chat": "Reader",
        "unfocused_dim": settings.get("unfocused_dim", 0),
    }
    # Tern omits preferences at their defaults; reapplying these on every
    # upgrade would reset the user's Transcript view (including Thinking).
    if settings.get("theme_light") not in THEMES:
        preset.update(surface_fold_work=True, surface_fold_thinking=True)
    installed = {entry.get("id") for entry in widgets if isinstance(entry, dict) and isinstance(entry.get("id"), str)}
    missing = [{"id": widget} for widget in WIDGETS if widget not in installed]
    if missing:
        preset["widgets"] = missing + widgets
    changed = any(settings.get(key) != value for key, value in preset.items())
    settings.update(preset)

    copy_files(ROOT / "themes", config / "themes", (f"{name}.css" for name in THEMES))
    copy_files(ROOT / "tern-projects", config / "plugins/claude-projects", MODULES)
    extensions = agent / "extensions"
    extensions.mkdir(parents=True, exist_ok=True)
    for name in EXTENSIONS:
        shutil.copyfile(ROOT / f"claude-{name}.ts", extensions / f"tern-claude-{name}.ts")

    if changed:
        settings_file.parent.mkdir(parents=True, exist_ok=True)
        file = tempfile.NamedTemporaryFile(
            mode="w", encoding="utf-8", dir=settings_file.parent, prefix=".claude-theme-", delete=False
        )
        temporary = Path(file.name)
        try:
            with file:
                json.dump(settings, file, ensure_ascii=False, indent=2)
                file.write("\n")
            temporary.replace(settings_file)
        finally:
            temporary.unlink(missing_ok=True)


def main():
    parser = argparse.ArgumentParser(description="Install a Claude-style theme for Tern and omp.")
    parser.add_argument("--workspace", choices=("Chat", "Code"), default="Code")
    parser.add_argument("--config-dir", type=Path, help="Override the Tern configuration directory")
    parser.add_argument("--omp-agent-dir", type=Path, help="Override the omp agent directory")
    args = parser.parse_args()
    try:
        config = (args.config_dir or tern_config_dir()).expanduser().resolve()
        agent = (args.omp_agent_dir or omp_agent_dir()).expanduser().resolve()
        install(config, agent, args.workspace)
    except (OSError, ValueError) as error:
        parser.exit(1, f"Installation failed: {error}\n")
    print(f"Installed Claude {args.workspace} in {config}")
    print(f"Installed omp workspace extensions in {agent / 'extensions'}")
    print("Restart Tern or run Reload settings, then open a new omp session.")


if __name__ == "__main__":
    main()
