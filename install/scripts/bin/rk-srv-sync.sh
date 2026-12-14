#!/usr/bin/env bash

set -euo pipefail

# Files and directories to sync
# Patterns:
#   /**      - recursive directory copy
#   **.ext   - recursive glob (matches in subdirs)
#   *.ext    - non-recursive glob (matches in dir only)
DOTFILES=(
    ".bin-local/**"
    ".bin/**"
    ".claude/commands/*.md"
    ".claude/settings.json"
    ".agents/AGENTS.md"
    ".agents/skills/**"
    ".config/Code/User/snippets/*.json"
    ".config/nvim/init.lua"
    ".config/tmux/*.conf"
    ".config/yazi/*.toml"
    ".config/yazi/plugins/**"
    ".ctags"
    ".editorconfig"
    ".emacs.d/custom.el"
    ".emacs.d/elpa/**.el"
    ".emacs.d/init.el"
    ".emacs.d/robenkleene/**"
    ".emacs.d/snippets/**"
    ".gitconfig"
    ".gitignore"
    ".hgignore"
    ".hgrc"
    ".hgrc-global"
    ".hushlogin"
    ".ignore"
    ".inputrc"
    ".local_alias"
    ".man-local/**"
    ".man/**"
    ".ripgreprc"
    ".tigrc"
    ".vim/*.vim"
    ".vim/after/**.vim"
    ".vim/autoload/plug.vim"
    ".vim/ftplugin/*.vim"
    ".vim/plugged/**.vim"
    ".vim/plugin/**.vim"
    ".vim/spell/en.utf-8.add"
    ".vim/spell/en.utf-8.add.spl"
    ".vimrc"
    ".vimrc_local.vim"
    ".zsh/**.zsh"
    ".zsh/zfunc/*"
    ".zprofile"
    ".zshenv"
    ".zshrc"
    ".zshrc_local.zsh"
)

usage() {
    echo "Usage: $(basename "$0") -H <hostname> [-d] [-v]"
    echo ""
    echo "Options:"
    echo "  -H <hostname>  Hostname (required)"
    echo "  -d             Dry run"
    echo "  -v             Verbose"
    echo "  -h             Help"
}

hostname=""
dry=false
verbose=false

while getopts ":H:dvh" option; do
  case "$option" in
    H)
      hostname="$OPTARG"
      ;;
    d)
      dry=true
      ;;
    v)
      verbose=true
      ;;
    h)
      usage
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

if [[ -z "$hostname" ]]; then
  usage
  exit 1
fi

# Build list of paths to sync
paths_to_sync=()

for item in "${DOTFILES[@]}"; do
    if [[ "$item" == *"/**" ]]; then
        # Recursive directory copy
        dir="${item%/**}"
        src_dir="$HOME/$dir"
        if [[ -d "$src_dir" ]]; then
            paths_to_sync+=("./$dir")
        else
            echo "Warning path not found: $src_dir"
        fi
    elif [[ "$item" == *"**"* && "$item" != *"/**" ]]; then
        # Recursive glob pattern (e.g., .vim/after/**.vim)
        dir="${item%%\*\**}"
        dir="${dir%/}"
        ext="${item##*\*\*.}"
        pattern="*.$ext"
        src_dir="$HOME/$dir"
        if [[ -d "$src_dir" ]]; then
            while IFS= read -r -d '' file; do
                rel_path="${file#$HOME/}"
                paths_to_sync+=("./$rel_path")
            done < <(find -L "$src_dir" -type f -name "$pattern" -print0 2>/dev/null)
        else
            echo "Warning path not found: $src_dir"
        fi
    elif [[ "$item" == *"*"* ]]; then
        # Non-recursive glob pattern (e.g., *.vim)
        dir="${item%/*}"
        pattern="${item##*/}"
        src_dir="$HOME/$dir"
        if [[ -d "$src_dir" ]]; then
            shopt -s nullglob
            for file in "$src_dir"/$pattern; do
                if [[ -f "$file" ]]; then
                    rel_path="${file#$HOME/}"
                    paths_to_sync+=("./$rel_path")
                fi
            done
            shopt -u nullglob
        else
            echo "Warning path not found: $src_dir"
        fi
    elif [[ -f "$HOME/$item" ]]; then
        paths_to_sync+=("./$item")
    elif [[ -d "$HOME/$item" ]]; then
        paths_to_sync+=("./$item")
    else
        echo "Warning path not found: $HOME/$item"
    fi
done

# Only sync the Claude Code and Codex files that are symlinks into `~/.agents`
# (the instructions and skills), because the apps also put their own files in
# these places (e.g., Claude's `synced` and Codex's `.system` skills)
shopt -s nullglob
for link in "$HOME/.claude/CLAUDE.md" "$HOME/.codex/AGENTS.md" \
    "$HOME"/.claude/skills/* "$HOME"/.codex/skills/*; do
    if [[ -L "$link" && "$(readlink "$link")" == "$HOME/.agents/"* ]]; then
        paths_to_sync+=("./${link#$HOME/}")
    fi
done
shopt -u nullglob

if [[ ${#paths_to_sync[@]} -eq 0 ]]; then
    echo "No files to sync"
    exit 0
fi

cd "$HOME"

# `--files-from` implies `-R` (recreate the paths relative to `$HOME` on the
# remote) but disables the `-r` from `-a`, so `-r` is needed to copy the
# directories in the list recursively
rsync_flags=(-arL --files-from=-)
# Skip Python's bytecode caches, which turn up inside the recursively copied
# directories (e.g., skill scripts)
rsync_flags+=(--exclude=__pycache__ --exclude='*.pyc')
if [[ "$verbose" = true ]]; then
    rsync_flags+=(-vv --itemize-changes)
else
    rsync_flags+=(-v)
fi
if [[ "$dry" = true ]]; then
    echo "Dry run"
    rsync_flags+=(--dry-run)
fi

# Recover from a stale SSH multiplexing master, i.e., one that's still running
# but refuses new sessions (e.g., after a network change or the remote
# rebooting), which otherwise forces a new login and disables multiplexing.
# Probe through the master without prompting, and if that fails, `-O stop`
# makes the old master stop accepting new sessions (existing sessions keep
# running), so the rsync connection below becomes the new master.
if ssh -O check "$hostname" 2>/dev/null &&
    ! ssh -o BatchMode=yes -o ControlMaster=no -o ConnectTimeout=10 \
        "$hostname" true 2>/dev/null; then
    ssh -O stop "$hostname" 2>/dev/null || true
fi

# Ignore exit code 23 (partial transfer due to error), and filter the
# corresponding `child ... exited with status 23` warning from stderr, leaving
# any other errors visible. The cause of the 23 is unknown; it's not the
# duplicate parent directories from `-R` (it only happens with a remote).
filter_status_23() {
    grep --line-buffered -v 'exited with status 23' >&2 || true
}

printf '%s\n' "${paths_to_sync[@]}" |
    rsync "${rsync_flags[@]}" . "$hostname:~/" 2> >(filter_status_23) ||
    [[ $? -eq 23 ]]
