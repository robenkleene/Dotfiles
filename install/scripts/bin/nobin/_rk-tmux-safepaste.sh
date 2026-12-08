#!/usr/bin/env bash

set -euo pipefail

# Prefer the system clipboard over tmux, since text copied in other apps never reaches the tmux buffer
if ~/.bin/nobin/_rk-system-clipboard.sh; then
  # `LANG=en_US.UTF-8` makes `pbpaste` output UTF-8 instead of mangling non-ASCII text under the `C` locale
  LANG=en_US.UTF-8 exec pbpaste
fi

if command -v tmux &>/dev/null && tmux has-session 2>/dev/null; then
  exec tmux saveb -
fi
