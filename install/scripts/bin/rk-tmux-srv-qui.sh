#!/usr/bin/env bash

if ! tmux info &> /dev/null; then
  echo "tmux isn't running" >&2
  exit 1
fi

if panes=$(~/.bin/rk-tmux-srv-ps); then
  echo "Panes found running commands:" >&2
  echo "$panes" >&2
  exit 1
fi

if [[ -n "${TMUX:-}" ]]; then
  echo "Don't kill the server while attached to it, detach first" >&2
  exit 1
fi

~/.bin/rk-tmux-srv-sav
tmux kill-server
