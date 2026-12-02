# Normal

- `]p`: Paste indented
- `P`: Paste without yanking in visual mode (note this can also be repeated with the `.` command)
- `zp`: Paste removing trailing whitespace (e.g., paste character-wise)
- `zP`: Paste removing trailing whitespace, without yanking first in visual mode (e.g., paste character-wise)

# Insert

- `^r <register>`: Paste in insert mode (also has a side effect of pasting character-wise instead of line-wise)
- `^r ^p <register>`: Paste in insert mode without indenting

# System Clipboard

Pasting with the terminal (e.g., `command-v`) sends the clipboard text to Vim as input, the same as typing it. Bracketed paste lets Vim tell the two apart, so the text is inserted literally instead of being run as commands or reindented.

## Bracketed Paste

- The terminal wraps pasted text in `ESC[200~` and `ESC[201~`, but only after the app enables bracketed paste by sending `ESC[?2004h`
- Vim sends `t_BE` to enable it on startup, and recognizes `t_PS` and `t_PE` as the start and end of a paste (`t_BD` disables it on exit)
- In normal mode, a paste inserts the text before the cursor, then returns to normal mode
- In insert mode, the text is inserted without `autoindent`, abbreviations, or mappings applying to it
- In command-line mode, the text is inserted into the command line
- The paste is undone with a single `u`
- The text doesn't go through a register, so it can't be used with a count or an operator (use `"+p` or `"*p` for that)
- In Neovim, pastes are handled by `vim.paste()` and can also be repeated with `.`
- See `:h xterm-bracketed-paste`

## Without Bracketed Paste

If bracketed paste is off, a paste in normal mode runs the text as commands. E.g., pasting `hello world` runs `h`, `e`, `l`, `l`, then `o` opens a new line and inserts the rest. In insert mode, each line is reindented by `autoindent`, so the indentation stacks up.

## Troubleshooting

- `:set t_BE?`: Check if bracketed paste is enabled (it's empty if it's off)
- Vim sets the codes from the `BE`, `BD`, `PS`, and `PE` terminfo capabilities for `$TERM`, and from its built-in codes for `xterm`-like terminals
- `infocmp -x <term> | grep -o 'BE=[^,]*'`: Check if a terminfo entry includes bracketed paste
- Inside `tmux`, `$TERM` is `tmux-256color` or `screen-256color`, whose terminfo only includes bracketed paste in newer versions of `ncurses`
- `tmux` passes bracketed paste through to an app only if the app enabled it
- If the terminfo entry is missing bracketed paste, set the codes in the `vimrc`:

``` vim
let &t_BE = "\<Esc>[?2004h"
let &t_BD = "\<Esc>[?2004l"
let &t_PS = "\<Esc>[200~"
let &t_PE = "\<Esc>[201~"
```

## Paste Option

Before bracketed paste, `:set paste` was used to paste from the system clipboard without using Vim's indent. It's not needed when bracketed paste is enabled.

The `unimpaired` plugin sets these bindings to assist with that process:

- `[op`: Enter insert mode with `:set paste` opening line before
- `]op`: Enter insert mode with `:set paste` opening line after
- `yop`: Enter insert mode with `:set paste` changing line
