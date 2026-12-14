#!/usr/bin/env python3

# Make every split in the current tmux window even, e.g., each row the same
# height and each pane in a row the same width
#
# tmux's own `select-layout -E` only evens out one split, and in tmux 3.8 it
# miscalculates a split that contains another split, so this rewrites the
# window's layout (tmux 3.8's JSON format) and applies it instead.
#
# Usage: rk-tmux-win-even [<target-window>]

import json
import subprocess
import sys


def tmux(*args):
    return subprocess.run(
        ["tmux", *args], check=True, capture_output=True, text=True
    ).stdout.strip()


def even_out(cell, x, y, width, height):
    cell.update(x=x, y=y, w=width, h=height)
    children = cell.get("c")
    if not children:
        return
    horizontal = cell["t"] == "h"
    # Each border between children takes one cell
    size = (width if horizontal else height) - (len(children) - 1)
    each, extra = divmod(size, len(children))
    offset = x if horizontal else y
    for index, child in enumerate(children):
        # Give the cells left over from dividing evenly to the first children
        child_size = each + (1 if index < extra else 0)
        if horizontal:
            even_out(child, offset, y, child_size, height)
        else:
            even_out(child, x, offset, width, child_size)
        offset += child_size + 1


def main():
    if len(sys.argv) > 1:
        window = sys.argv[1]
    else:
        window = tmux("display-message", "-p", "#{window_id}")
    # Applying a layout unzooms the window, e.g., when the terminal is resized
    if tmux("display-message", "-p", "-t", window, "#{window_zoomed_flag}") == "1":
        return
    layout = json.loads(
        tmux("display-message", "-p", "-t", window, "#{window_layout}")
    )
    if layout.get("V") != 2:
        sys.exit(f"Unsupported tmux layout version: {layout.get('V')}")
    root = layout["L"]
    even_out(root, root["x"], root["y"], root["w"], root["h"])
    tmux("select-layout", "-t", window, json.dumps(layout, separators=(",", ":")))


if __name__ == "__main__":
    main()
