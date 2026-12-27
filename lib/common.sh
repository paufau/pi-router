#!/usr/bin/env bash
# Entry point for every module: strict mode, all helpers, config loading.
set -euo pipefail

LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "$LIB_DIR")"

# shellcheck disable=SC1090
for helper in log assert fs state net pihole; do source "$LIB_DIR/$helper.sh"; done
unset helper

# load_env_file <file>: read NAME=value lines literally. Unlike `source`, nothing in a value is
# expanded or executed, so a password may contain $, #, backticks and spaces. A value may be wrapped
# in one pair of quotes. Comments are whole lines starting with #.
load_env_file() {
  local file=$1 line name value
  local assignment='^[[:space:]]*([A-Za-z_][A-Za-z0-9_]*)=(.*)$'
  local double_quoted='^"(.*)"$'
  local single_quoted="^'(.*)'\$"

  while IFS= read -r line || [[ -n "$line" ]]; do
    if [[ ! "$line" =~ $assignment ]]; then
      continue
    fi

    name="${BASH_REMATCH[1]}"
    value="${BASH_REMATCH[2]}"
    value="${value%"${value##*[![:space:]]}"}" # trim trailing whitespace

    if [[ "$value" =~ $double_quoted || "$value" =~ $single_quoted ]]; then
      value="${BASH_REMATCH[1]}"
    fi

    printf -v "$name" '%s' "$value"
  done <"$file"
}

# get_env_names <file>: the variable names a .env file assigns.
get_env_names() {
  sed -nE 's/^[[:space:]]*([A-Za-z_][A-Za-z0-9_]*)=.*/\1/p' "$1"
}

# Every variable in .env.example must also be in .env, so a missing one is reported by name
# instead of as an "unbound variable" halfway through a module.
# SHOULD_* must be exactly true or false: "yes" would otherwise silently count as false.
assert_env_complete() {
  local name

  for name in $(get_env_names "$ROOT_DIR/.env.example"); do
    if [[ -z "${!name+set}" ]]; then
      die "$name is missing from .env (see .env.example)"
    fi

    if [[ "$name" == SHOULD_* ]]; then
      assert_one_of "$name" true false
    fi
  done
}

# .env is the only config file. It is parsed, never executed.
# Plain shell variables on purpose: not exported, so passwords do not leak into child processes.
load_config() {
  if [[ ! -f "$ROOT_DIR/.env" ]]; then
    die ".env not found: cp .env.example .env and fill it in"
  fi

  load_env_file "$ROOT_DIR/.env"
  assert_env_complete
}

# to_bool <command...>: prints "true" or "false", to keep a check's result in a named variable:
#   is_already_active="$(to_bool is_con_active "$con")"
to_bool() {
  if "$@"; then
    echo true
  else
    echo false
  fi
}

has_command() { command -v "$1" >/dev/null; }

# to_json_array a b -> ["a","b"]
to_json_array() {
  local items="" item
  for item in "$@"; do items+="${items:+,}\"$item\""; done
  printf '[%s]' "$items"
}

# Never stop to ask: keep the existing version of a changed config file.
run_apt_get() {
  DEBIAN_FRONTEND=noninteractive apt-get -y \
    -o Dpkg::Options::=--force-confdef \
    -o Dpkg::Options::=--force-confold \
    "$@"
}

install_packages() { run_apt_get install "$@"; }
