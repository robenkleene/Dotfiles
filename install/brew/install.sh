#!/usr/bin/env bash

set -euo pipefail

subcommand=(install)
while getopts ":mch" option; do
  case "$option" in
    c)
      subcommand=(cleanup -f)
      ;;
    h)
      echo "Usage: command [-hf] [-p <file_path>]"
      exit 0
      ;;
    :)
      echo "Option -OPTARG requires an argument" >&2
      exit 1
      ;;
    \?)
      echo "Invalid option: -OPTARG" >&2
      exit 1
      ;;
  esac
done

cd "$(dirname "$0")" || exit 1

if [[ "$(uname)" = "Darwin" ]]; then
  # if [[ -f "$HOME/.robenkleene" ]]; then
    cd macos
    brew bundle "${subcommand[@]}"
  # else
  #   cd macos
  #   brew bundle "${subcommand[@]}"
  # fi
elif [[ "$(uname)" = "Linux" ]]; then
  if [[ -f "$HOME/.robenkleene" ]]; then
    cd linux
    brew bundle "${subcommand[@]}"
  else
    cd minimal
    brew bundle "${subcommand[@]}"
  fi
else
  echo "Error: Unsupported platform" >&2
  exit 1
fi
