#!/usr/bin/env bash

if ! tmux info &> /dev/null; then
  echo "tmux isn't running" >&2
  exit 2
fi

# Panes sitting at a shell prompt are idle, anything else is a command
# Each pane is listed with its quoted `tmux` target (`'<session>:<window>.<pane>'`)
# and window name, so it can be found to quit the command, e.g., with `tmux
# switch-client -t <target>`
# Exits like `grep`: 0 if panes are running commands, 1 if none are
panes=$(tmux list-panes -a -F "'#{session_name}:#{window_index}.#{pane_index}' (#{window_name})"$'\t'"#{pane_current_command}" | grep --extended-regexp --invert-match $'\t(zsh|bash|fish|nu)$')
status=$?
if [[ $status -ne 0 ]]; then
  exit 1
fi

echo "$panes" | column -t -s $'\t'
