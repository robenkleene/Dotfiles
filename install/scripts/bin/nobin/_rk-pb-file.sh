#!/usr/bin/env bash

set -euo pipefail

# Writes the clipboard to `<path>`, or to `<host>:<path>` with `-H`, and prints the path, in host format with `-H`, unless `-l` is also given. It's run by `p`, which checks the arguments and documents them in `p -h`.

host=false
host_local=false
while getopts "Hl" option; do
  case "$option" in
    H)
      host=true
      ;;
    l)
      host_local=true
      ;;
    *)
      exit 1
      ;;
  esac
done
shift $((OPTIND - 1))

image_class=""
extension="txt"
# Only the system clipboard can hold an image, otherwise the tmux buffer is text
if ~/.bin/nobin/_rk-system-clipboard.sh; then
  # `clipboard info` lists each type on the clipboard with its size, e.g., `«class PNGf», 366217, TIFF picture, 306394`
  clipboard_info=$(osascript -e 'clipboard info')

  # The first `<class>:<extension>` pair found wins, so `«class PNGf»` is preferred when the clipboard offers several image types
  for candidate in "«class PNGf»:png" "JPEG picture:jpg" "TIFF picture:tiff" "GIF picture:gif"; do
    if [[ $clipboard_info == *"${candidate%:*}"* ]]; then
      image_class=${candidate%:*}
      extension=${candidate##*:}
      break
    fi
  done

  if [[ -z "$image_class" && $clipboard_info != *"«class utf8»"* ]]; then
    echo "Error: No image or text on the clipboard" >&2
    exit 1
  fi
fi

# Sets `p` to the file to write for the path `$1`: a new `clipboard-XXXXXX.$2` inside it if it's a directory, otherwise the path with `.$2` added if its name has no extension, which must not exist yet. It's POSIX `sh` so the same code runs on the remote host with `-H`, and it's in single quotes, so it can't contain one.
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
  # `${p%/*}` is the folder to write into, e.g., `foo` for `foo/` or `foo/bar`, and an empty one is `/`
  case $p in
    */*) dir=${p%/*} ;;
    *) dir=. ;;
  esac
  if [ ! -d "${dir:-/}" ]; then
    echo "Error: No directory ${dir:-/}" >&2
    exit 1
  fi
  # `?*` keeps a leading `.` from counting as an extension, e.g., `.foo` becomes `.foo.txt`
  case ${p##*/} in
    ?*.*) ;;
    *) p=$p.$extension ;;
  esac
  if [ -e "$p" ]; then
    echo "Error: $p already exists" >&2
    exit 1
  fi
fi
'

# Prints the remote home directory and the absolute path of `$p`, each on a line, for the local side to format, since `printf %q` isn't POSIX. Like `resolve_path_sh`, it's POSIX `sh` in single quotes, so it can't contain one.
print_path_sh='
case $p in
  */*) dir=${p%/*} ;;
  *) dir=. ;;
esac
base=$(cd "${dir:-/}" && pwd -P) || exit
# Keep the root directory from making `//`
case $base in
  /) base= ;;
esac
printf "%s\n" "$HOME" "$base/${p##*/}"
'

# Writes the clipboard to the local file `$1`
write_clipboard() {
  local path=$1
  if [[ -n "$image_class" ]]; then
    # `POSIX file` doesn't resolve relative paths against the working directory, so make `path` absolute
    if [[ $path != /* ]]; then
      path=$PWD/$path
    fi
    osascript - "$path" <<EOF
on run argv
  set f to open for access POSIX file (item 1 of argv) with write permission
  try
    write (the clipboard as $image_class) to f
  on error message
    close access f
    error message
  end try
  close access f
end run
EOF
  else
    # The same clipboard `p` pastes from, i.e., the tmux buffer when the system clipboard isn't reachable. It's read before writing, so a failure leaves no empty file, and `printf x` keeps `$(...)` from stripping trailing newlines.
    local text
    text=$(~/.bin/nobin/_rk-tmux-safepaste.sh && printf x)
    printf '%s' "${text%x}" > "$path"
  fi
}

if [[ $host == true ]]; then
  hostname=${1%%:*}
  remote_path=${1#*:}
  # `ssh` starts in the remote home directory, so an empty path means there
  [[ -n "$remote_path" ]] || remote_path=.

  tmp_dir=$(mktemp -d "${TMPDIR:-/tmp}/_rk-pb-file-XXXXXX")
  trap 'rm -rf "$tmp_dir"' EXIT
  write_clipboard "$tmp_dir/clipboard"

  # `remote_path` goes to the remote shell unquoted, since it's already in shell syntax, e.g., `c -H` escapes it with `printf %q`, and `~` should expand to the remote home directory
  path=$(ssh "$hostname" "set -- $remote_path $extension
# More than two arguments means \`remote_path\` was split by an unescaped space
if [ \$# -ne 2 ]; then
  echo 'Error: The path splits into several words, give one path with its spaces escaped, e.g., as \`c -H\` copies it' >&2
  exit 1
fi
$resolve_path_sh
cat > \"\$p\" || exit
$print_path_sh" < "$tmp_dir/clipboard")
  remote_home=${path%%$'\n'*}
  path=${path#*$'\n'}
  if [[ $host_local == true ]]; then
    # The way `c <path>` copies it on the host, i.e., with the home directory as `~` and spaces escaped, e.g., for `p -Hl <host>:<path> | c`
    if [[ $path == "$remote_home"/* ]]; then
      path="~${path#"$remote_home"}"
    fi
    echo "${path// /\\ }"
  else
    # The way `c -H` copies it
    printf '%s:%q\n' "$hostname" "$path"
  fi
else
  path=$(sh -c "$resolve_path_sh"'
printf "%s\n" "$p"' sh "$1" "$extension")
  write_clipboard "$path"
  echo "$path"
fi
