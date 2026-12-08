#!/usr/bin/env bash

set -euo pipefail

usage() {
  echo "Usage: $(basename "$0") [-H] [<path>]"
  echo ""
  echo "Pastes to STDOUT, or writes the image or text on the clipboard to <path>"
  echo "and prints the path."
  echo ""
  echo "If <path> is a directory, the file is a new"
  echo "\`clipboard-XXXXXX.<extension>\` in it. If <path> has no extension, the"
  echo "clipboard's (e.g., \`.png\`) is added."
  echo ""
  echo "Options:"
  echo "  -H  <path> is on another host, in host format (<host>:<path>), e.g.,"
  echo "      copied with \`c -H\`"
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

if [[ $host == true ]]; then
  exec ~/.bin/nobin/_rk-pb-file.sh -H "$@"
elif [[ $# -gt 0 ]]; then
  exec ~/.bin/nobin/_rk-pb-file.sh "$@"
else
  exec ~/.bin/nobin/_rk-tmux-safepaste.sh
fi
