#!/usr/bin/env bash

set -euo pipefail

if [[ -f "$HOME/.robenkleene" ]]; then
  if ! command -v codex &> /dev/null; then
    curl -fsSL https://chatgpt.com/codex/install.sh | sh
  fi
fi
