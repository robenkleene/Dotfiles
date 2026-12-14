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

# History deletion
# Deleting an entry removes only that instance of the line, whatever the
# history options (e.g., `hist_ignore_all_dups` off keeps the line's other
# instances), by removing its record from `$HISTFILE` and reloading the history
# from the file. The file is edited rather than written from this shell's
# history (`fc -W`), because the file also has the commands other shells have
# run since this one started, which writing over it would drop.

# Print how many entries after an event have the same text, which identifies
# an instance of a line that's in the history more than once
_history_later_count() {
  local -i count=0 event
  for event in ${(k)history[(Re)$history[$1]]}; do
    (( event > $1 )) && (( count++ ))
  done
  print $count
}

# Print the event of the instance of a line with the given number of later
# instances, or of the oldest instance if there are fewer
_history_event() {
  local -a events=(${(on)${(k)history[(Re)$1]}})
  (( $#events )) || return 1
  local -i index=$(( $#events - $2 ))
  print $events[$(( index < 1 ? 1 : index ))]
}

# Print a line the way zsh writes it to `$HISTFILE` (e.g., non-ASCII
# characters are metafied and a newline is a `\` ending the line), by having
# zsh write it to a temporary file
_history_file_form() {
  emulate -L zsh
  local HISTORY_IGNORE=
  local tmp_dir
  tmp_dir=$(mktemp -d "${TMPDIR:-/tmp}/rk-history-XXXXXX") || return
  {
    fc -p "$tmp_dir/history" 1 1
    print -rs -- "$1"
    fc -W
    fc -P
    local form="$(<"$tmp_dir/history")"
    # Without the timestamp `extended_history` adds
    print -rn -- "${form#: <->:<->;}"
  } always {
    rm -rf "$tmp_dir"
  }
}

# Delete a record from `$HISTFILE`: the instance of a line (in its file form)
# with the given number of later instances
_delete_history_file_record() {
  emulate -L zsh
  local -a lines records
  local line record=
  lines=("${(@f)$(<$HISTFILE)}")
  # A record continues onto the next line while a line ends in `\`
  for line in "${lines[@]}"; do
    record+=$line
    if [[ $line == *\\ ]]; then
      record+=$'\n'
      continue
    fi
    records+=("$record")
    record=
  done
  [[ -n $record ]] && records+=("$record")
  local -i index count=0
  for (( index = $#records; index > 0; index-- )); do
    # Without the timestamp `extended_history` adds
    if [[ ${records[index]#: <->:<->;} == "$1" ]]; then
      (( count++ == $2 )) && break
    fi
  done
  (( index )) || return
  records[index]=()
  local tmp_file
  tmp_file=$(mktemp "$HISTFILE.XXXXXX") || return
  if print -rl -- "${records[@]}" > "$tmp_file"; then
    mv "$tmp_file" "$HISTFILE"
  else
    rm -f "$tmp_file"
    return 1
  fi
}

# Delete the entry at an event from the history, both in this shell and in
# `$HISTFILE`
_delete_history_entry() {
  if [[ -z $HISTFILE || ! -f $HISTFILE ]]; then
    zle -M "No history file to delete from"
    return 1
  fi
  local form
  form=$(_history_file_form "$history[$1]") &&
    _delete_history_file_record "$form" $(_history_later_count $1)
  # Reload even if the line isn't in the file (e.g., it was left out by
  # `hist_ignore_space`), which drops it from this shell's history
  fc -p $HISTFILE $HISTSIZE $SAVEHIST
}

# Fetch the previous command for editing and delete it from history
# Useful for fixing typos: press the binding, fix the command, hit enter
# If a history entry has been recalled (e.g., with up arrow), delete that entry
# instead and recall the one before it, so repeating the binding deletes a run
# of entries
_fix_previous_command() {
  if (( HISTNO < HISTCMD )); then
    local -i previous_event=$(( HISTNO - 1 ))
    local -i has_previous=${+history[$previous_event]}
    local previous="${history[$previous_event]-}"
    local -i previous_later=0
    if (( has_previous )); then
      previous_later=$(_history_later_count $previous_event)
      # The deleted entry won't be a later instance once it's gone
      [[ $history[$HISTNO] == "$previous" ]] && (( previous_later-- ))
    fi
    _delete_history_entry $HISTNO || return
    # The reloaded history has new event numbers, so find the entry before the
    # deleted one by its text and how many instances of it come after it
    local event
    if (( has_previous )) &&
        event=$(_history_event "$previous" $previous_later); then
      HISTNO=$event
    else
      # The deleted entry was the oldest, so return to an empty line
      HISTNO=$HISTCMD
      BUFFER=
    fi
    CURSOR=$#BUFFER
    return
  fi
  local -i last=${${(z)$(fc -l -1)}[1]}
  BUFFER="$history[$last]"
  CURSOR=$#BUFFER
  _delete_history_entry $last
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
