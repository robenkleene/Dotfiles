#!/usr/bin/env bash

idle=false
while getopts ":i" option; do
  case "$option" in
    i)
      idle=true
      ;;
    \?)
      echo "Invalid option: -$OPTARG" >&2
      exit 2
      ;;
  esac
done

if ! tmux info &> /dev/null; then
  echo "tmux isn't running" >&2
  exit 2
fi

# Panes sitting at a shell prompt are idle, anything else is a command
shells=$'\t(zsh|bash|fish|nu)$'

# `-i` lists the idle panes instead, by pane ID (e.g., `%3`) and shell, for
# scripts to act on them, e.g., with `tmux send-keys -t <pane_id>`
if [[ "$idle" == true ]]; then
  tmux list-panes -a -F "#{pane_id}"$'\t'"#{pane_current_command}" | grep --extended-regexp "$shells"
  exit
fi

# Each pane is listed with its quoted `tmux` target (`'<session>:<window>.<pane>'`)
# and window name, so it can be found to quit the command, e.g., with `tmux
# switch-client -t <target>`
# Exits like `grep`: 0 if panes are running commands, 1 if none are
panes=$(tmux list-panes -a -F "'#{session_name}:#{window_index}.#{pane_index}' (#{window_name})"$'\t'"#{pane_current_command}" | grep --extended-regexp --invert-match "$shells")
status=$?
if [[ $status -ne 0 ]]; then
  exit 1
fi

echo "$panes" | column -t -s $'\t'
