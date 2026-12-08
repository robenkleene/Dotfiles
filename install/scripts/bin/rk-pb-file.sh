#!/usr/bin/env bash

set -euo pipefail

usage() {
  echo "Usage: $(basename "$0") [<path>]"
  echo ""
  echo "Writes the image or text on the clipboard to <path>, and prints the path."
  echo ""
  echo "If <path> is a directory, or there's no <path>, the file is a new"
  echo "\`clipboard-XXXXXX.<extension>\` in it, or in the current directory. If"
  echo "<path> has no extension, the clipboard's (e.g., \`.png\`) is added."
  echo ""
  echo "Options:"
  echo "  -h  Help"
}

while getopts "h" option; do
  case "$option" in
    h)
      usage
      exit 0
      ;;
    \?)
      usage >&2
      exit 1
      ;;
  esac
done
shift $((OPTIND - 1))

if [[ $# -gt 1 ]]; then
  usage >&2
  exit 1
fi

# `clipboard info` lists each type on the clipboard with its size, e.g., `«class PNGf», 366217, TIFF picture, 306394`
clipboard_info=$(osascript -e 'clipboard info')

image_class=""
extension=""
# The first `<class>:<extension>` pair found wins, so `«class PNGf»` is preferred when the clipboard offers several image types
for candidate in "«class PNGf»:png" "JPEG picture:jpg" "TIFF picture:tiff" "GIF picture:gif"; do
  if [[ $clipboard_info == *"${candidate%:*}"* ]]; then
    image_class=${candidate%:*}
    extension=${candidate##*:}
    break
  fi
done

if [[ -z "$image_class" ]]; then
  if [[ $clipboard_info == *"«class utf8»"* ]]; then
    extension="txt"
  else
    echo "Error: No image or text on the clipboard" >&2
    exit 1
  fi
fi

# Sets `p` to the file to write for the path `$1`: a new `clipboard-XXXXXX.$2` inside it if it's a directory, otherwise the path with `.$2` added if its name has no extension.
resolve_path_sh='
p=$1
extension=$2
if [ -d "$p" ]; then
  # Leave out the `./` for the current directory, so the printed path is just the name
  case $p in
    .) template=clipboard-XXXXXX ;;
    *) template=${p%/}/clipboard-XXXXXX ;;
  esac
  # `mktemp` reserves a unique name, which is then swapped for the same name with `.$extension` added
  placeholder=$(mktemp "$template") || exit
  rm "$placeholder"
  p=$placeholder.$extension
else
  # `?*` keeps a leading `.` from counting as an extension, e.g., `.foo` becomes `.foo.txt`
  case ${p##*/} in
    ?*.*) ;;
    *) p=$p.$extension ;;
  esac
fi
'

# Writes the clipboard to the local file `$1`
write_clipboard() {
  local path=$1
  if [[ -n "$image_class" ]]; then
    # `POSIX file` doesn't resolve relative paths against the working directory, so make `path` absolute
    if [[ $path != /* ]]; then
      path=$PWD/$path
    fi
    # `set eof f to 0` truncates an existing file, otherwise `write` leaves its trailing bytes in place
    osascript - "$path" <<EOF
on run argv
  set f to open for access POSIX file (item 1 of argv) with write permission
  try
    set eof f to 0
    write (the clipboard as $image_class) to f
  on error message
    close access f
    error message
  end try
  close access f
end run
EOF
  else
    # `LANG=en_US.UTF-8` makes `pbpaste` output UTF-8 instead of mangling non-ASCII text under the `C` locale
    LANG=en_US.UTF-8 pbpaste > "$path"
  fi
}

path=$(sh -c "$resolve_path_sh"'
printf "%s\n" "$p"' sh "${1:-.}" "$extension")
write_clipboard "$path"
echo "$path"
