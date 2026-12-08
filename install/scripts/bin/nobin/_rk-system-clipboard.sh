#!/usr/bin/env bash

# Exits successfully if the system clipboard is reachable with `pbcopy` and `pbpaste`, i.e., on a Mac and not over SSH, where they'd use the remote Mac's clipboard instead of the local one

[[ "$(uname)" = "Darwin" && -z "${SSH_TTY:-}" ]]
