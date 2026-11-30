#!/usr/bin/env bash

set -euo pipefail

force="false"
delete="false"
while getopts ":Dp:d:n:fh" option; do
  case "$option" in
    p)
      file_path="$OPTARG"
      ;;
    d)
      destination_dir="$OPTARG"
      ;;
    D)
      delete="true"
      ;;
    n)
      destination_num="$OPTARG"
      ;;
    f)
      force="true"
      ;;
    h)
      echo "Usage: $(basename "$0") [-hDf] [-p <file_path>] [-d <destination_dir>] [-n <destination_num>]"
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

if [ -z "${destination_dir:-}" ]; then
  echo "Destination dir must be set with -d" >&2
  exit 1
fi

if [ ! -e "$destination_dir" ]; then
  mkdir -p "$destination_dir"
elif [ ! -d "$destination_dir" ]; then
  echo "Destination $destination_dir exist and it's not a directory" >&2
  exit 1
fi

source="$file_path"
filename=$(basename -- "$source")
filename="${filename%.*}"
title=$(echo "$filename" | awk '{print toupper($0)}')
dest="$destination_dir/$filename".${destination_num:-1}
if [[ "$delete" = "true" ]]; then
  if [[ "$force" == "true" ]]; then
    rm "$dest"
  else
    echo "Deleting $dest"
  fi
  exit 0
fi
if [[ -e "$dest" ]]; then
  if [[ "$force" == "true" ]]; then
    rm "$dest"
  else
    echo "Warning: Skipping $dest because it already exists, using $source" >&2
    exit 0
  fi
fi

pandoc --standalone --to man --from markdown <({ echo "% ${title} Reference"; cat "$source"; }) --output "$dest"
