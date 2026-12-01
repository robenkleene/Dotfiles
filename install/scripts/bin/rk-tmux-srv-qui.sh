#!/usr/bin/env bash

if ! tmux info &> /dev/null; then
  echo "tmux isn't running" >&2
  exit 1
fi

# Panes sitting at a shell prompt are idle, anything else is a command
# Each pane is listed with its quoted `tmux` target (`'<session>:<window>.<pane>'`)
# and window name, so it can be found to quit the command, e.g., with `tmux
# switch-client -t <target>`
panes=$(tmux list-panes -a -F "#{pane_current_command}"$'\t'"'#{session_name}:#{window_index}.#{pane_index}' (#{window_name})" | grep --extended-regexp --invert-match $'^(zsh|bash|fish|nu)\t')
status=$?
if [[ $status -eq 0 ]]; then
  echo "Panes found running commands:" >&2
  echo "$panes" | column -t -s $'\t' >&2
  exit 1
fi

if [[ -n "${TMUX:-}" ]]; then
  echo "Don't kill the server while attached to it, detach first" >&2
  exit 1
fi

~/.bin/rk-tmux-srv-sav
tmux kill-server
