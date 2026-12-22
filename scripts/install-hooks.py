#!/usr/bin/env python3
"""Connects the agents on this Mac to Narsil.   Usage: install-hooks.py [--remove]

Claude Code and Codex get hooks, OpenCode gets a plugin. All of them do nothing outside Narsil: only its
terminals set NARSIL_STATUS. An agent that is not installed is skipped; what is there already is kept.
"""
import json
import os
import shutil
import sys
import time

REMOVE = "--remove" in sys.argv
# The variable marks our entries; the second one is the app's earlier name, Pult.
MARKS = ("NARSIL_STATUS", "PULT_STATUS")


def ours(entry):
    return any(mark in entry.get("command", "") for mark in MARKS)


def command(suffix):
    """Writes the hook's report aside and renames it, so that the app never reads half of one."""
    target = '$NARSIL_STATUS' if not suffix else '${NARSIL_STATUS%.json}' + suffix
    return (f'if [ -n "$NARSIL_STATUS" ]; then f="{target}"; cat > "$f.$$" && mv -f "$f.$$" "$f"; '
            'else cat > /dev/null; fi')


CLAUDE_EVENTS = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PostToolUseFailure",
                 "PermissionRequest", "Notification", "Stop", "StopFailure"]
CODEX_EVENTS = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PermissionRequest",
                "Stop", "Interrupt"]


def install(path, events, hook):
    path = os.path.realpath(path)
    settings = {}
    if os.path.exists(path):
        with open(path) as file:
            settings = json.load(file)  # A broken file stops here and stays as it is.
        backup = f"{path}.before-narsil-{time.strftime('%Y%m%d-%H%M%S')}"
        shutil.copy2(path, backup)
        print("Backup:", backup)

    hooks = settings.setdefault("hooks", {})
    for event in events:
        groups = []
        for group in hooks.get(event, []):
            others = [h for h in group.get("hooks", []) if not ours(h)]
            if others:
                groups.append({**group, "hooks": others})
        if not REMOVE:
            groups.append({"matcher": "*", "hooks": [{"type": "command", "command": hook}]})
        if groups:
            hooks[event] = groups
        else:
            hooks.pop(event, None)

    # An earlier version read the limits through a status line.
    if ours(settings.get("statusLine", {})):
        del settings["statusLine"]

    temporary = path + ".narsil-new"
    with open(temporary, "w") as file:
        json.dump(settings, file, indent=2, ensure_ascii=False)
        file.write("\n")
    if os.path.exists(path):
        shutil.copymode(path, temporary)
    os.replace(temporary, path)
    print("Removed from" if REMOVE else "Installed in", path)


def home(variable, default):
    return os.path.expanduser(os.environ.get(variable) or default)


claude = home("CLAUDE_CONFIG_DIR", "~/.claude")
if os.path.isdir(claude) or shutil.which("claude"):
    os.makedirs(claude, exist_ok=True)
    install(os.path.join(claude, "settings.json"), CLAUDE_EVENTS, command(""))

codex = home("CODEX_HOME", "~/.codex")
if os.path.isdir(codex) or shutil.which("codex"):
    os.makedirs(codex, exist_ok=True)
    install(os.path.join(codex, "hooks.json"), CODEX_EVENTS, command(".codex.json"))
    if not REMOVE:
        print("Codex runs new hooks only after you trust them: type /hooks in Codex once.")

opencode = os.path.join(home("XDG_CONFIG_HOME", "~/.config"), "opencode")
if os.path.isdir(opencode) or shutil.which("opencode"):
    plugin = os.path.join(opencode, "plugins", "narsil")
    shutil.rmtree(os.path.join(opencode, "plugins", "pult"), ignore_errors=True)
    if REMOVE:
        shutil.rmtree(plugin, ignore_errors=True)
    else:
        os.makedirs(plugin, exist_ok=True)
        source = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "plugins", "opencode", "tui.ts")
        shutil.copy(source, os.path.join(plugin, "tui.ts"))
    print("Removed" if REMOVE else "Installed", plugin)
