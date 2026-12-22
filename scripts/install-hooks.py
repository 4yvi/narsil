#!/usr/bin/env python3
"""Adds Pult's hooks to ~/.claude/settings.json, keeping what is there.   Usage: install-hooks.py [--remove]

The hook does nothing outside Pult: only its terminals set PULT_STATUS.
"""
import json
import os
import shutil
import sys
import time

EVENTS = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PostToolUseFailure",
          "PermissionRequest", "Notification", "Stop", "StopFailure"]
# Written aside and renamed, so that the app never reads half a report.
COMMAND = ('if [ -n "$PULT_STATUS" ]; then cat > "$PULT_STATUS.$$" && mv -f "$PULT_STATUS.$$" "$PULT_STATUS"; '
           'else cat > /dev/null; fi')

path = os.path.realpath(os.path.expanduser("~/.claude/settings.json"))
settings = {}
if os.path.exists(path):
    with open(path) as file:
        settings = json.load(file)  # A broken file stops here and stays as it is.
    backup = f"{path}.before-pult-{time.strftime('%Y%m%d-%H%M%S')}"
    shutil.copy2(path, backup)
    print("Backup:", backup)

hooks = settings.setdefault("hooks", {})
for event in EVENTS:
    groups = []
    for group in hooks.get(event, []):
        others = [hook for hook in group.get("hooks", []) if "PULT_STATUS" not in hook.get("command", "")]
        if others:
            groups.append({**group, "hooks": others})
    if "--remove" not in sys.argv:
        groups.append({"matcher": "*", "hooks": [{"type": "command", "command": COMMAND}]})
    if groups:
        hooks[event] = groups
    else:
        hooks.pop(event, None)

# An earlier version read the limits through a status line.
if "PULT_STATUS" in settings.get("statusLine", {}).get("command", ""):
    del settings["statusLine"]

temporary = path + ".pult-new"
with open(temporary, "w") as file:
    json.dump(settings, file, indent=2, ensure_ascii=False)
    file.write("\n")
if os.path.exists(path):
    shutil.copymode(path, temporary)
os.replace(temporary, path)
print("Removed" if "--remove" in sys.argv else "Installed", "in", path)
