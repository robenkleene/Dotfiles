#!/usr/bin/env bash

set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd -P)
# Link the agent instructions and each skill from the private `Settings` repo,
# which is only cloned on personal machines
agents_source="$HOME/Developer/Settings/Install/agents"
if [[ -d "$agents_source" ]]; then
  source ~/.bin/nobin/_rk-symlink.sh
  mkdir -p "$HOME/.config/agents" "$HOME/.claude/skills"
  # Clean up dead symlinks, e.g., to skills that were removed or moved
  find -L "$HOME/.config/agents" "$HOME/.claude/skills" -maxdepth 1 -type l -exec rm {} +
  safe_symlink "$agents_source/AGENTS.md" "$HOME/.config/agents/AGENTS.md"
  for skill in "$agents_source/Skills"/*/; do
    skill="${skill%/}"
    safe_symlink "$skill" "$HOME/.claude/skills/$(basename "$skill")"
  done
fi

if [[ -f "$HOME/.robenkleene" ]]; then
  if ! command -v claude &> /dev/null; then
    curl -fsSL https://claude.ai/install.sh | bash
  fi
fi

# `|| true` because `set -e` would otherwise exit here when `claude` isn't
# installed
executable_path=$(command -v -- "claude" || true)

# if [[ "$executable_path" != "$HOME/.brew/bin/claude" ]]; then
if [[ "$executable_path" != "$HOME/.local/bin/claude" ]]; then
  if [ ! -e "$HOME/.claude/" ]; then
    # Create the directory so that the symlink isn't created later
    mkdir "$HOME/.claude/"
  elif [ -L "$HOME/.claude/" ]; then
    echo "Warning: $HOME/.claude/ is a symlink for alternative install" >&2
  fi

  if [ ! -e "$HOME/.claude/CLAUDE.md" ]; then
    cd "$(dirname "$0")" && cd ../.. || exit 1
    source_dir=$(pwd -P);
    if [ -e "$source_dir/claude/CLAUDE.md" ]; then 
      ln -s "$source_dir/claude/CLAUDE.md" "$HOME/.claude/CLAUDE.md"
    fi
  fi

  if [ ! -e "$HOME/.claude/commands" ]; then
    cd "$(dirname "$0")" && cd ../.. || exit 1
    source_dir=$(pwd -P);
    if [ -d "$source_dir/claude/commands" ]; then
      ln -s "$source_dir/claude/commands" "$HOME/.claude/commands"
    fi
  fi

  # Comment this out as this dir doesn't currently exist
  # if [ ! -e "$HOME/.claude/robenkleene" ]; then
  #   cd "$(dirname "$0")" && cd ../.. || exit 1
  #   source_dir=$(pwd -P);
  #   ln -s "$source_dir/claude/robenkleene" "$HOME/.claude/robenkleene"
  # fi
fi

exec "$script_dir/install-plugins.sh"
