#!/bin/bash
# Фейковый запрос разрешения: в маскоте появится карточка, а сюда напечатается то, что получил бы Claude Code
echo "Жду ответа в маскоте (до 45 сек)..."
RESP=$(curl -s -m 50 -X POST --data-binary '{
  "hook_event_name":"PermissionRequest","session_id":"demo","cwd":"/tmp/plant-scan",
  "tool_name":"Bash","tool_use_id":"t1",
  "tool_input":{"command":"rm -rf build && python3 train.py --epochs 50 --data ./datasets/hydroponics","description":"Пересобрать и запустить обучение"},
  "permission_suggestions":[{"type":"addRules","rules":[{"toolName":"Bash","ruleContent":"python3 train.py:*"}],"behavior":"allow","destination":"localSettings"}]
}' http://127.0.0.1:47823/permission)
echo "Ответ для Claude Code: ${RESP:-<пусто — спросит в редакторе>}"
