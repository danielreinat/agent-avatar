#!/bin/sh

# Fast, non-blocking bridge from Codex/Claude hooks to the Elixir application.
# The JSON event remains on stdin; only provider and iTerm session metadata are added.

PROVIDER="${1:-}"
SOCKET_PATH="${AGENT_AVATAR_SOCKET:-$HOME/Library/Application Support/AgentAvatar/events.sock}"
USER_ID="$(/usr/bin/id -u 2>/dev/null || printf unknown)"
INBOX_PATH="${AGENT_AVATAR_INBOX:-/tmp/agent-avatar-$USER_ID/inbox}"
TERMINAL_REFERENCE="${ITERM_SESSION_ID:-}"

case "$PROVIDER" in
  codex|claude|codex_usage|claude_usage) ;;
  *) exit 0 ;;
esac

# Codex can execute hooks from a long-lived process whose ITERM_SESSION_ID was
# inherited from a different tab. Its parent process still has the actual iTerm
# pane connected to stdin/stdout, so prefer that TTY whenever it is available.
TTY_PATH="${AGENT_AVATAR_TTY:-}"

if [ -z "$TTY_PATH" ] && [ -x /usr/sbin/lsof ]; then
  TTY_PATH="$(
    /usr/sbin/lsof -a -p "$PPID" -d 0,1,2 2>/dev/null |
      /usr/bin/awk '$NF ~ "^/dev/ttys[0-9]+$" {print $NF; exit}'
  )"
fi

case "$TTY_PATH" in
  /dev/*) TERMINAL_REFERENCE="tty:$TTY_PATH" ;;
esac

# Codex hooks can run inside a sandbox that intentionally blocks Unix sockets.
# An atomically renamed file in /tmp crosses that boundary without granting the
# hook network access. The OTP inbox consumes it within 100 ms.
umask 077

if /bin/mkdir -p "$INBOX_PATH" 2>/dev/null; then
  TEMP_EVENT="$(/usr/bin/mktemp "$INBOX_PATH/.event.XXXXXX" 2>/dev/null)"

  if [ -n "$TEMP_EVENT" ]; then
    {
      printf '%s\n' "$PROVIDER"
      printf '%s\n' "$TERMINAL_REFERENCE"
      /bin/cat
    } >"$TEMP_EVENT"

    if /bin/mv "$TEMP_EVENT" "$TEMP_EVENT.ready" 2>/dev/null; then
      exit 0
    fi

    /bin/rm -f "$TEMP_EVENT" 2>/dev/null
  fi
fi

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
  printf '%s\n' "$TERMINAL_REFERENCE"
  /bin/cat
} | "$SENDER" -U --send-only --idle-timeout 1s "$SOCKET_PATH" >/dev/null 2>&1 || true

exit 0
