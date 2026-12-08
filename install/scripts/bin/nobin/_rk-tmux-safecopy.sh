#!/usr/bin/env bash

set -euo pipefail

# `$TMUX` instead of `tmux has-session` keeps this simple, though it's wrong for `emacsclient`, whose `$TMUX` is from when the Emacs server started
if [[ -n "${TMUX:-}" ]]; then
  # `-w` flag also syncs this to the system clipboard, including over SSH (with `OSC 52`)
  exec tmux loadb -w -
fi

if ~/.bin/nobin/_rk-system-clipboard.sh; then
  exec pbcopy
fi

# `printf x` keeps `$(...)` from stripping trailing newlines, then it's removed
text=$(cat; printf x)
text=${text%x}

# Outside tmux, `_rk-tmux-safepaste.sh` still pastes from the tmux buffer if there's a server, so load it there too
if command -v tmux &>/dev/null && tmux has-session 2>/dev/null; then
  printf '%s' "$text" | tmux loadb -
fi

# `{ : >/dev/tty; }` checks that a controlling terminal exists before writing `OSC 52` to it
if { : >/dev/tty; } 2>/dev/null; then
  printf '\e]52;c;%s\a' "$(printf '%s' "$text" | base64 | tr -d '\n')" > /dev/tty
fi
