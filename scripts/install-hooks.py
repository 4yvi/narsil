#!/usr/bin/env python3
"""Adds Pult's hooks and status line to ~/.claude/settings.json, keeping what is there.   Usage: install-hooks.py [--remove]

Both do nothing outside Pult: only its terminals set PULT_STATUS. The status line is how Claude Code
tells the plan limits; it shows nothing, and a status line of your own is left alone.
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

# The limits are the account's, so every tab writes the one file, next to the folder of statuses.
# A report without them (before the first answer) must not replace one that has them.
STATUS_LINE = ('if [ -n "$PULT_STATUS" ]; then input=$(cat); case $input in *\'"rate_limits"\'*) '
               'f="${PULT_STATUS%/*/*}/limits.json"; printf %s "$input" > "$f.$$" && mv -f "$f.$$" "$f";; esac; '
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

line = settings.get("statusLine")
if line is None or "PULT_STATUS" in line.get("command", ""):
    if "--remove" in sys.argv:
        settings.pop("statusLine", None)
    else:
        settings["statusLine"] = {"type": "command", "command": STATUS_LINE}
else:
    print("You have a status line of your own, left as it is: Pult will not show the limits.")

temporary = path + ".pult-new"
with open(temporary, "w") as file:
    json.dump(settings, file, indent=2, ensure_ascii=False)
    file.write("\n")
if os.path.exists(path):
    shutil.copymode(path, temporary)
os.replace(temporary, path)
print("Removed" if "--remove" in sys.argv else "Installed", "in", path)
