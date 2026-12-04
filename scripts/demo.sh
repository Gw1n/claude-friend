#!/bin/bash
# Прогоняет фейковые события, чтобы проверить менюбар без Claude Code
U=http://127.0.0.1:47823/event
send() { curl -s -m 1 -X POST --data-binary "$1" $U >/dev/null || echo "Приложение не запущено?"; }

send '{"hook_event_name":"UserPromptSubmit","session_id":"a","cwd":"/tmp/plant-scan","prompt":"почини парсер датасета"}'
send '{"hook_event_name":"PreToolUse","session_id":"a","cwd":"/tmp/plant-scan","tool_name":"Agent","tool_input":{"description":"исследовать формат"}}'
send '{"hook_event_name":"PreToolUse","session_id":"a","cwd":"/tmp/plant-scan","tool_name":"Agent","tool_input":{"description":"написать тесты"}}'
send '{"hook_event_name":"UserPromptSubmit","session_id":"b","cwd":"/tmp/minecraft","prompt":"добавь команду /home"}'
send '{"hook_event_name":"PreToolUse","session_id":"b","cwd":"/tmp/minecraft","tool_name":"Bash","tool_input":{"command":"./gradlew build"}}'
echo "Две сессии работают. Через 4 сек вторая попросит разрешение..."
sleep 4
send '{"hook_event_name":"Notification","session_id":"b","cwd":"/tmp/minecraft","message":"Claude needs your permission to use Bash"}'
sleep 4
echo "...а первая закончит."
send '{"hook_event_name":"Stop","session_id":"a","cwd":"/tmp/plant-scan"}'
sleep 3
echo "Команда упала..."
send '{"hook_event_name":"PostToolUseFailure","session_id":"b","cwd":"/tmp/minecraft","tool_name":"Bash","tool_input":{"command":"./gradlew build"}}'
sleep 3
echo "...а тесты прошли."
send '{"hook_event_name":"PostToolUse","session_id":"b","cwd":"/tmp/minecraft","tool_name":"Bash","tool_input":{"command":"pytest -q"}}'
