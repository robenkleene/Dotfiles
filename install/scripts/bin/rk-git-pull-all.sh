#!/usr/bin/env bash

set -e
set -o pipefail

text_only="false"
while getopts ":th" option; do
  case "$option" in
    t)
      text_only="true"
      ;;
    h)
      echo "Usage: $(basename "$0") [-ht]"
      exit 0
      ;;
    :)
      echo "Option -$OPTARG requires an argument" >&2
      exit 1
      ;;
    \?)
      echo "Invalid option: -$OPTARG" >&2
      exit 1
      ;;
  esac
done

if [[ "$text_only" == "false" ]]; then
  ~/.bin/nobin/_rk-egit.sh -u
else
  if [[ ! -f "$HOME/.robenkleene" ]]; then
    # Bit of a hack to avoid pulling twice on non-personal machine since these
    # should be added to `egit` on those machines
    exit 0
  fi
fi

if [[ -x ~/.bin-local/rk-repos-lint ]]; then
  ~/.bin-local/rk-repos-lint
fi

~/.bin/nobin/_rk-sgitt.sh -u
if [[ "$text_only" == "true" ]]; then
  exit 0
fi

~/.bin/nobin/_rk-sgitp.sh -u
if [[ "$(uname)" = "Darwin" ]]; then
  ~/.bin/nobin/_rk-sgitm.sh -u
fi
