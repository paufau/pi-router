#!/usr/bin/env bash
# File helpers.

# has_file_content <path> <content>: true if the file exists and holds exactly this text.
has_file_content() {
  local path=$1 content=$2
  [[ -f "$path" && "$(<"$path")" == "$content" ]]
}

# write_file <path> <content>: create or replace the file, leaving it untouched when already identical.
write_file() {
  local path=$1 content=$2

  if has_file_content "$path" "$content"; then
    return 0
  fi

  mkdir -p "$(dirname "$path")"
  printf '%s\n' "$content" >"$path"
}

# get_file_var <file> <NAME>: value of NAME=... in an env-style file; empty if the file or the name is missing.
get_file_var() {
  local file=$1 name=$2

  if [[ ! -f "$file" ]]; then
    return 0
  fi

  sed -n "s/^$name=//p" "$file" | tail -n 1 | tr -d '"'
}

# download_file <url> <path>
download_file() {
  local url=$1 path=$2
  curl -fsSL "$url" -o "$path"
}
