#!/usr/bin/env python3
"""Добавляет (или убирает с --uninstall) хуки Claude Friend в ~/.claude/settings.json.
Остальные твои настройки и хуки не трогает, перед изменением делает бэкап."""
import json
import os
import shutil
import sys
import time

PORT = 47823
BASE = f"http://127.0.0.1:{PORT}/"
CMD = (f"curl -s -m 1 -X POST -H 'Content-Type: application/json' "
       f"--data-binary @- {BASE}event >/dev/null 2>&1 || true")
# Ждёт твоего ответа в маскоте и печатает решение для Claude Code.
# Приложение не запущено или ты не ответил — пустой вывод, и Claude Code спросит как обычно.
PERM_CMD = (f"curl -s -m 50 -X POST -H 'Content-Type: application/json' "
            f"--data-binary @- {BASE}permission 2>/dev/null || true")
EVENTS = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse",
          "Notification", "Stop", "SessionEnd", "PermissionRequest",
          "PostToolUseFailure", "StopFailure"]
LEGACY = ["SubagentStop"]  # раньше ставили, теперь только чистим
WITH_MATCHER = {"PreToolUse", "PostToolUse", "PermissionRequest", "PostToolUseFailure"}

path = os.path.expanduser("~/.claude/settings.json")
uninstall = "--uninstall" in sys.argv

settings = {}
if os.path.exists(path):
    with open(path) as f:
        settings = json.load(f)
    backup = f"{path}.bak-{time.strftime('%Y%m%d-%H%M%S')}"
    shutil.copy(path, backup)
    print(f"Бэкап: {backup}")

hooks = settings.setdefault("hooks", {})
for ev in EVENTS + LEGACY:
    groups = []
    for g in hooks.get(ev, []):
        own = [h for h in g.get("hooks", []) if BASE not in h.get("command", "")]
        if own:
            g["hooks"] = own
            groups.append(g)
    if not uninstall and ev in EVENTS:
        if ev == "PermissionRequest":
            entry = {"hooks": [{"type": "command", "command": PERM_CMD, "timeout": 55}]}
        else:
            entry = {"hooks": [{"type": "command", "command": CMD, "timeout": 2}]}
        if ev in WITH_MATCHER:
            entry["matcher"] = "*"
        groups.append(entry)
    if groups:
        hooks[ev] = groups
    else:
        hooks.pop(ev, None)
if not hooks:
    settings.pop("hooks")

os.makedirs(os.path.dirname(path), exist_ok=True)
with open(path, "w") as f:
    json.dump(settings, f, indent=2, ensure_ascii=False)
    f.write("\n")

print("Хуки удалены." if uninstall else "Хуки установлены. Перезапусти открытые сессии Claude Code.")
