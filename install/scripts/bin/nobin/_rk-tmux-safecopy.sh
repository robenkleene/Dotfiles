#!/usr/bin/env bash

set -euo pipefail

# `printf x` keeps `$(...)` from stripping trailing newlines, then it's removed
text=$(cat; printf x)
text=${text%x}

# `$TMUX` instead of `tmux has-session` keeps this simple, though it's wrong for `emacsclient`, whose `$TMUX` is from when the Emacs server started
if [[ -n "${TMUX:-}" ]]; then
  # `-w` flag also syncs this to the system clipboard, including over SSH (with `OSC 52`)
  printf '%s' "$text" | tmux loadb -w -
elif command -v tmux &>/dev/null && tmux has-session 2>/dev/null; then
  # Outside tmux, `_rk-tmux-safepaste.sh` still pastes from the tmux buffer if there's a server, so load it there too. Without `-w`, since that would send `OSC 52` to another terminal's tmux client.
  printf '%s' "$text" | tmux loadb -
fi

# `pbcopy` even inside tmux, since `-w` only reaches the system clipboard if the terminal supports `OSC 52`, and `_rk-tmux-safepaste.sh` pastes with `pbpaste`
if ~/.bin/nobin/_rk-system-clipboard.sh; then
  # `LANG=en_US.UTF-8` makes `pbcopy` read UTF-8 instead of mangling non-ASCII text under the `C` locale
  printf '%s' "$text" | LANG=en_US.UTF-8 pbcopy
# Inside tmux, `-w` already sent `OSC 52`. `{ : >/dev/tty; }` checks that a controlling terminal exists before writing it.
elif [[ -z "${TMUX:-}" ]] && { : >/dev/tty; } 2>/dev/null; then
  printf '\e]52;c;%s\a' "$(printf '%s' "$text" | base64 | tr -d '\n')" > /dev/tty
fi
