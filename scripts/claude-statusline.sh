#!/bin/sh

INPUT="$(/bin/cat)"
SUPPORT_DIR="$HOME/Library/Application Support/AgentAvatar"
HOOK="$SUPPORT_DIR/bin/avatar-hook"
ORIGINAL_COMMAND_FILE="$SUPPORT_DIR/claude-statusline-original-command"

if [ -x "$HOOK" ]; then
  printf '%s' "$INPUT" | "$HOOK" claude_usage
fi

if [ -s "$ORIGINAL_COMMAND_FILE" ]; then
  ORIGINAL_COMMAND="$(/bin/cat "$ORIGINAL_COMMAND_FILE")"
  printf '%s' "$INPUT" | /bin/zsh -lc "$ORIGINAL_COMMAND"
fi

exit 0
