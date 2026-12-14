#!/usr/bin/env bash

set -euo pipefail

if ! tmux info &> /dev/null; then
  echo "tmux isn't running" >&2
  exit 1
fi

# Restart zsh in every pane sitting at a zsh prompt, e.g., to pick up changes to
# `.zshrc`. Panes running a command are left alone.
panes=$(~/.bin/rk-tmux-srv-ps -i | awk -F '\t' '$2 == "zsh" { print $1 }' || true)

# The pane this runs from has this script in the foreground, so it isn't listed
# as idle. Its keys are typed anyway when it was started from zsh, and zsh reads
# them once this script exits.
if [[ -n "${TMUX_PANE:-}" && "$(ps -o comm= -p "$PPID")" == "zsh" ]]; then
  panes+=$'\n'"$TMUX_PANE"
fi

count=0
while read -r pane; do
  [[ -z "$pane" ]] && continue
  # `C-u` clears a half-typed command first, so it isn't run with `exec zsh`
  tmux send-keys -t "$pane" C-u 'exec zsh' Enter
  count=$((count + 1))
done <<< "$panes"

echo "Restarted zsh in $count panes" >&2
