#!/usr/bin/env bash
# Runs the modules in order. Every module is idempotent and can be run alone.
#   sudo ./setup.sh               all modules
#   sudo ./setup.sh wifi-ap nat   only modules whose name contains these words
#   ./setup.sh --list
set -euo pipefail
cd "$(dirname "$0")"
source lib/log.sh

get_module_name() { basename "$1" .sh; }

list_modules() {
  local path
  for path in setup/*.sh; do get_module_name "$path"; done
}

# get_modules_matching <word>: paths of the modules whose name contains the word.
get_modules_matching() {
  local word=$1
  local matches=(setup/*"$word"*.sh)
  if [[ ! -e "${matches[0]}" ]]; then
    die "no module matches '$word' (try --list)"
  fi

  printf '%s\n' "${matches[@]}"
}

get_selected_modules() {
  local word

  if [[ $# -eq 0 ]]; then
    printf '%s\n' setup/*.sh
    return 0
  fi

  for word in "$@"; do get_modules_matching "$word"; done
}

main() {
  local selected_modules path

  if [[ "${1:-}" == "--list" ]]; then
    list_modules
    return 0
  fi

  selected_modules="$(get_selected_modules "$@")"
  while IFS= read -r path; do
    printf '\n\033[1m##### %s #####\033[0m\n' "$(get_module_name "$path")"
    bash "$path" </dev/null
  done <<<"$selected_modules"
}

main "$@"
