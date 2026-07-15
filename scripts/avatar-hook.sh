#!/bin/sh

# Fast, non-blocking bridge from Codex/Claude hooks to the Elixir application.
# The JSON event remains on stdin; only provider and iTerm session metadata are added.

PROVIDER="${1:-}"
SOCKET_PATH="${AGENT_AVATAR_SOCKET:-$HOME/Library/Application Support/AgentAvatar/events.sock}"

case "$PROVIDER" in
  codex|claude) ;;
  *) exit 0 ;;
esac

if [ ! -S "$SOCKET_PATH" ]; then
  exit 0
fi

if [ -x /opt/homebrew/bin/ncat ]; then
  SENDER=/opt/homebrew/bin/ncat
elif command -v ncat >/dev/null 2>&1; then
  SENDER="$(command -v ncat)"
else
  # Nmap's ncat closes a Unix socket cleanly on stdin EOF. The macOS nc client
  # waits for a response and can stall a lifecycle hook, so fail open instead.
  exit 0
fi

{
  printf '%s\n' "$PROVIDER"
  printf '%s\n' "${ITERM_SESSION_ID:-}"
  /bin/cat
} | "$SENDER" -U --send-only --idle-timeout 1s "$SOCKET_PATH" >/dev/null 2>&1 || true

exit 0
