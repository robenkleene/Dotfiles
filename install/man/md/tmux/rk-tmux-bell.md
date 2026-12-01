`tmux` shows a `!` next to a window in the current session if a pane in that window triggers a bell.

Do `sleep 5; printf '\a'` in a pane to test a bell.

Note that `tmux` does not notify for bells in other sessions, and the terminal client also won't get notifications of bells in other sessions. Instead, the right side of the status bar shows a `!` if a window in any session has a bell.

- `<prefix>M-n` / `<prefix>M-p`: Go to the next / previous window with a bell, across all sessions (going to a window clears its bell, so repeating `<prefix>M-n` goes through each bell)
- `<prefix>W`: Window tree mode, only showing windows with a bell, across all sessions
