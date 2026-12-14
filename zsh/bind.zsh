# Don't use `^s` `^q` for freeze and resume
unsetopt flowcontrol

# Don't exit the shell with `^d`
setopt ignore_eof

# Shift tab to reverse menu selection
# Load the `menuselect` map first
zmodload zsh/complist
bindkey -M menuselect '^[[Z' reverse-menu-complete
# Start completion from the end instead of just inserting `[Z`
bindkey -e '^[[Z' reverse-menu-complete

# Set all bindings for Emacs keys
# For some reason the pattern search bindings on Linux weren't setting without
# this
bindkey -e

# Widgets

# Edit in editor
autoload -z edit-command-line
zle -N edit-command-line
bindkey -e "^X^E" edit-command-line

autoload -Uz select-word-style
# `shell` deletes the last parameter, including strings and shell commands
# default_word_style="shell"
default_word_style="default"
select-word-style $default_word_style

# Cycle through previous parameters
# To use this, first use `M-.` to insert the last parameter of a previous
# command, then use `M-,` to cycle through the previous arguments of that
# command
# Use undo if you go too far
autoload -Uz copy-earlier-word
zle -N copy-earlier-word
bindkey -e "^[m" copy-earlier-word

# Swap shell arguments instead of words with `M-t`, so quoted strings and
# command substitutions, e.g., `"foo bar"` or `$(foo bar)`, are swapped whole
autoload -Uz transpose-words-match match-words-by-style
zle -N transpose-words-match
# `transpose-words-match` looks up styles using `$WIDGET`, which stays
# `_shell_transpose_words` when it's called with `zle`
zstyle ':zle:_shell_transpose_words' word-style shell
_shell_transpose_words() {
  local curcontext=":zle:$WIDGET"
  local -a matched_words
  match-words-by-style
  # `matched_words[3,4]` are the spaces around the cursor, both are empty inside
  # an argument, and `matched_words[5]` is the argument after the cursor, which
  # is empty at the end of the line. In either case, move to the start of the
  # current argument, so like `transpose-words`, the previous argument is
  # swapped with this one.
  if [[ -z $matched_words[3]$matched_words[4] || -z $matched_words[5] ]]; then
    CURSOR=${#matched_words[1]}
  fi
  zle transpose-words-match
}
zle -N _shell_transpose_words
bindkey -e "^[t" _shell_transpose_words

_shell_backward_kill_word() {
  # `bash` consideres only alphanumeric characters as part of words 
  select-word-style bash
  zle backward-kill-word
  select-word-style $default_word_style
}
zle -N _shell_backward_kill_word
# With `WORDCHARS` set it's more predicatable to just use the default
# `backwards_kill_word`, because that will use the identical `WORDCHARS` setting
# as moving by word
# _shell_backward_kill_word() {
#   local save_wordchars=$WORDCHARS
#   # Use default `WORDCHARS` that, e.g., includes `/`
#   WORDCHARS='*?_-.[]~=/&;!#$%^(){}<>'
#   zle backward-kill-word
#   WORDCHARS=$save_wordchars
# }
# zle -N _shell_backward_kill_word

_system_copy_line() {
  printf "%s" "$BUFFER" | ~/.bin/nobin/_rk-tmux-safecopy.sh
}
zle -N _system_copy_line

_system_kill_line() {
  zle kill-whole-line
  printf "%s" "$CUTBUFFER" | ~/.bin/nobin/_rk-tmux-safecopy.sh
}
zle -N _system_kill_line

_system_copy_region_as_kill() {
  zle copy-region-as-kill
  # Deactivate region
  # zle set-mark-command -n -1
  printf "%s" "$CUTBUFFER" | ~/.bin/nobin/_rk-tmux-safecopy.sh
}
zle -N _system_copy_region_as_kill

# Pop a history list pushed with `fc -p` without writing it to `$HISTFILE`,
# which popping does otherwise, and which would drop the commands other shells
# have run since the list was read
_pop_history_unsaved() {
  # `fc -P` restores `$HISTFILE`
  unset HISTFILE
  fc -P
}

# Whether `_delete_history_entry` has pushed a history list that's still on the
# history stack
typeset -gi _history_deletion_pushed=0

# Delete an entry from the history, both in this shell and in `$HISTFILE`
# The file is read first, because it has the commands other shells have run
# since this one started, which writing this shell's history over it would
# drop
# `HISTORY_IGNORE` only sees an entry's text, so this deletes every copy of the
# line, which only matters with `hist_ignore_all_dups` off
_delete_history_entry() {
  # Without a history file, `fc -p` would take `$HISTSIZE` as the file name
  if [[ -z $HISTFILE ]]; then
    zle -M "No history file to delete from"
    return 1
  fi
  # The file is read in place of this shell's history, so this shell's commands
  # need to already be in it, which these options do by appending each command
  # as it's run
  if [[ ! -o inc_append_history && ! -o inc_append_history_time &&
      ! -o share_history ]]; then
    zle -M "Deleting history needs inc_append_history, inc_append_history_time, or share_history"
    return 1
  fi
  # `fc -p` is the only way to replace this shell's history, and it keeps the
  # history it replaces on a stack, so pop the lists pushed here (the last
  # deletion's included) to keep one extra copy of the history, rather than two
  # more for each deletion
  if (( _history_deletion_pushed )); then
    _pop_history_unsaved
  fi
  fc -p $HISTFILE $HISTSIZE $SAVEHIST
  # Add the entry to any pattern that's already set, rather than replacing it
  local HISTORY_IGNORE="(${HISTORY_IGNORE:+$HISTORY_IGNORE|}${(b)1})"
  fc -W
  _pop_history_unsaved
  fc -p $HISTFILE $HISTSIZE $SAVEHIST
  _history_deletion_pushed=1
}

# Fetch the previous command for editing and delete it from history
# Useful for fixing typos: press the binding, fix the command, hit enter
# If a history entry has been recalled (e.g., with up arrow), delete that entry
# instead and recall the one before it, so repeating the binding deletes a run
# of entries
_fix_previous_command() {
  if (( HISTNO < HISTCMD )); then
    local entry="$history[$HISTNO]"
    # The entry to recall, skipping entries with the same text as the deleted
    # one, which are deleted too
    local -i event=$(( HISTNO - 1 ))
    while (( ${+history[$event]} )) && [[ $history[$event] == "$entry" ]]; do
      (( event-- ))
    done
    local previous="${history[$event]-}"
    # The reloaded history has new event numbers, so the entry to recall is
    # found by its text, and by how many copies of it come after it in case
    # `hist_ignore_all_dups` is off
    local -i later=0 other
    for other in ${(k)history[(Re)$previous]}; do
      (( other > event )) && (( later++ ))
    done
    _delete_history_entry "$entry" || return
    local -a matches=(${(on)${(k)history[(Re)$previous]}})
    if [[ -n "$previous" ]] && (( $#matches )); then
      local -i index=$(( $#matches - later ))
      HISTNO=$matches[$(( index < 1 ? 1 : index ))]
    else
      # The deleted entry was the oldest (or the one before it is gone too,
      # e.g., it matches `HISTORY_IGNORE`), so return to an empty line
      HISTNO=$HISTCMD
      BUFFER=
    fi
    CURSOR=$#BUFFER
    return
  fi
  local -i last=${${(z)$(fc -l -1)}[1]}
  local entry="$history[$last]"
  _delete_history_entry "$entry" || return
  BUFFER="$entry"
  CURSOR=$#BUFFER
}
zle -N _fix_previous_command

# Override bracketed paste to set the mark before pasting, this makes it easy to
# quote pasted text with `M-"` (`quote-region`)
function rk/bracketed-paste {
  zle set-mark-command
  zle .bracketed-paste
  # Arrange to display highlighting if necessary
  if [[ -z $zle_highlight || -n ${(M)zle_highlight:#paste:*} ]]; then
    zle -R
    zle .read-command && zle -U - "$KEYS"
  fi
}
zle -N bracketed-paste rk/bracketed-paste


# This should already be defined
# typeset -A key
# key=(
#     BackSpace  "${terminfo[kbs]}"
#     Home       "${terminfo[khome]}"
#     End        "${terminfo[kend]}"
#     Insert     "${terminfo[kich1]}"
#     Delete     "${terminfo[kdch1]}"
#     Up         "${terminfo[kcuu1]}"
#     Down       "${terminfo[kcud1]}"
#     Left       "${terminfo[kcub1]}"
#     Right      "${terminfo[kcuf1]}"
#     PageUp     "${terminfo[kpp]}"
#     PageDown   "${terminfo[knp]}"
# )

# `⌥⌫` to delete previous word
# This works on Linux
bindkey -e "^[${key[BackSpace]}" _shell_backward_kill_word
# This is the only thing that seems to work on macOS
bindkey -e "^[^?" _shell_backward_kill_word
# bindkey -e "^w" _shell_backward_kill_word
bindkey -e "^X^X" _system_kill_line
bindkey -e "^X^P" _fix_previous_command
bindkey -e "^[W" _system_copy_region_as_kill
bindkey -e "^[w" _system_copy_region_as_kill

# Fix option forward / backward word, seems to work my default on macOS but
# not Linux
bindkey "^[[1;3D" backward-word
bindkey "^[[1;3C" forward-word

# `zsh` is supposed to have this `_complete_help` binding default, but for some
# reason it's missing
bindkey -e "^Xh" _complete_help
# By default, `^U` kills the whole line, rather than backwards
bindkey -e '^U' backward-kill-line

# Search history based on first word
# This works for Linux
# bindkey -e "${key[Up]}" up-line-or-search
# bindkey -e "${key[Down]}" down-line-or-search 
# # This is the only thing that seems to work on macOS
# bindkey -e "^[[A" up-line-or-search
# bindkey -e "^[[B" down-line-or-search

# Search history for entire search term before cursor
# This is more consistent with `vim`
autoload -U up-line-or-beginning-search
autoload -U down-line-or-beginning-search
zle -N up-line-or-beginning-search
zle -N down-line-or-beginning-search

# This has an odd side effect where if an edit command is performed, even one
# that has no affect on the `BUFFER`, then commands will restart as a search,
# typically causing the history back and forward keys to appear not to work,
# because they are now performing a search
# Don't bind '^P' and '^N' Vim doesn't bind these either, they just do normal
# history traversal
# bindkey -e '^P' up-line-or-beginning-search
# bindkey -e '^N' down-line-or-beginning-search
if [[ -n "${key[Up]}" ]]; then
  bindkey -e "${key[Up]}" up-line-or-beginning-search
fi
if [[ -n "${key[Down]}" ]]; then
  bindkey -e "${key[Down]}" down-line-or-beginning-search
fi
# This is the only thing that seems to work on macOS
bindkey -e "^[[A" up-line-or-beginning-search
bindkey -e "^[[B" down-line-or-beginning-search

# Allow globs in history search
bindkey "^R" history-incremental-pattern-search-backward
bindkey "^S" history-incremental-pattern-search-forward

# Ignore F1-F12
# Because accidently entering these just enters garbage in the prompt
bindkey -s '^[OP' ''   # F1
bindkey -s '^[OQ' ''   # F2
bindkey -s '^[OR' ''   # F3
bindkey -s '^[OS' ''   # F4
bindkey -s '^[[15~' '' # F5
bindkey -s '^[[17~' '' # F6
bindkey -s '^[[18~' '' # F7
bindkey -s '^[[19~' '' # F8
bindkey -s '^[[20~' '' # F9
bindkey -s '^[[21~' '' # F10
bindkey -s '^[[23~' '' # F11
bindkey -s '^[[24~' '' # F12
