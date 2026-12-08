#!/usr/bin/env bash

set -euo pipefail

usage() {
  echo "Usage: $(basename "$0") [<path>]"
  echo "       $(basename "$0") -H <host>:<path>"
  echo ""
  echo "Pastes to STDOUT, or writes the image or text on the clipboard to <path>"
  echo "and prints the path."
  echo ""
  echo "If <path> is a directory, the file is a new"
  echo "\`clipboard-XXXXXX.<extension>\` in it. If <path> has no extension, the"
  echo "clipboard's (e.g., \`.png\`) is added."
  echo ""
  echo "Options:"
  echo "  -H  Write to <path> on <host>, e.g., a path copied with \`c -H\`"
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

if [[ $# -gt 1 || ( $host == true && ( $# -eq 0 || $1 != *:* ) ) ]]; then
  usage >&2
  exit 1
fi

if [[ $host == true ]]; then
  exec ~/.bin/nobin/_rk-pb-file.sh -H "$1"
elif [[ $# -gt 0 ]]; then
  exec ~/.bin/nobin/_rk-pb-file.sh "$1"
else
  exec ~/.bin/nobin/_rk-tmux-safepaste.sh
fi
