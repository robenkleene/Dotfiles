#!/usr/bin/env bash

set -euo pipefail

# Prefer the system clipboard over tmux, since text copied in other apps never reaches the tmux buffer
if ~/.bin/nobin/_rk-system-clipboard.sh; then
  # `LANG=en_US.UTF-8` makes `pbpaste` output UTF-8 instead of mangling non-ASCII text under the `C` locale, and `printf x` keeps `$(...)` from stripping trailing newlines
  text=$(LANG=en_US.UTF-8 pbpaste && printf x)
  text=${text%x}
  # `pbpaste` prints nothing for an image
  if [[ -z "$text" ]]; then
    echo "Error: No text on the clipboard, use \`p <path>\` to write an image to a file" >&2
    exit 1
  fi
  printf '%s' "$text"
  exit 0
fi

if command -v tmux &>/dev/null && tmux has-session 2>/dev/null; then
  exec tmux saveb -
fi

echo "Error: No clipboard, there's no tmux server and the system clipboard isn't reachable" >&2
exit 1
