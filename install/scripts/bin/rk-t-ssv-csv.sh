#!/usr/bin/env bash

set -euo pipefail

# Convert space-delimited to `.csv`
~/.bin/rk-f-trim-trailing | sed -E 's/[[:space:]]+/, /g'
