#!/usr/bin/env bash

set -euo pipefail

usage() {
  echo "Usage: $(basename "$0") [-H] [<path>...]"
  echo ""
  echo "Copies the absolute <path>s, or STDIN if there are none, without the"
  echo "trailing newline if STDIN is a single line."
  echo ""
  echo "Options:"
  echo "  -H  Copy in host format (<host>:<path>), for \`ssh\`, \`scp\`, etc."
  echo "  -h  Help"
}

host=false

while getopts "Hh" option; do
  case "$option" in
    H)
      host=true
      ;;
    h)
      usage
      exit 0
      ;;
    \?)
      usage >&2
      exit 1
      ;;
  esac
done
shift $((OPTIND - 1))

for arg in "$@"; do
  if [[ ! -e $arg ]]; then
    echo "$arg does not exist" >&2
    exit 1
  fi
done

if [[ $host == true ]]; then
  # Default to the current directory, since host format only makes sense for
  # paths
  [[ $# -gt 0 ]] || set -- "$PWD"
  # `realpath` instead of `rk-path-abs` because `~` would expand to the remote
  # home directory, and `%q` escapes each path for the shell, e.g., for
  # `p -H`, which passes it to the remote shell
  hostname=$(hostname)
  path=$(realpath "$@" | while IFS= read -r line; do
    printf '%s:%q\n' "$hostname" "$line"
  done)
elif [[ $# -gt 0 ]]; then
  # `$(...)` strips `rk-path-abs`'s trailing newline so it isn't copied
  path=$(~/.bin/rk-path-abs "$@")
else
  # `printf x` keeps `$(...)` from stripping trailing newlines, then it's
  # removed
  text=$(cat; printf x)
  text=${text%x}
  # Drop the trailing newline of a single line, for `p -H <host>:<path> | c`,
  # which copies the path `p` wrote to, since pasting it with the newline
  # would run the command it's pasted into. Text with several lines is
  # copied as is.
  if [[ ${text%$'\n'} != *$'\n'* ]]; then
    text=${text%$'\n'}
  fi
  printf '%s' "$text" | ~/.bin/nobin/_rk-tmux-safecopy.sh
  exit 0
fi

printf '%s' "$path" | ~/.bin/nobin/_rk-tmux-safecopy.sh
# Print the copied path as feedback
printf '%s\n' "$path"
