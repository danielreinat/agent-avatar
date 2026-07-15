#!/bin/sh

HOOK="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)/avatar-hook.sh"
export ITERM_SESSION_ID="${ITERM_SESSION_ID:-demo-session}"

printf '%s' '{"hook_event_name":"SessionStart","session_id":"codex-demo","cwd":"/tmp/demo","permission_mode":"default"}' | "$HOOK" codex
sleep 0.15
printf '%s' '{"hook_event_name":"UserPromptSubmit","session_id":"claude-demo","cwd":"/tmp/demo","permission_mode":"auto"}' | "$HOOK" claude
sleep 0.15
printf '%s' '{"hook_event_name":"SubagentStart","session_id":"codex-demo","agent_id":"explorer-1","agent_type":"explorer","cwd":"/tmp/demo"}' | "$HOOK" codex
sleep 0.15
printf '%s' '{"hook_event_name":"PermissionRequest","session_id":"claude-demo","tool_name":"Bash","tool_input":{"command":"git push origin feature/avatar","description":"Publicar la rama"},"message":"Claude necesita tu permiso","permission_mode":"auto","cwd":"/tmp/demo"}' | "$HOOK" claude
