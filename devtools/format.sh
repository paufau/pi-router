#!/usr/bin/env bash
# Formats every shell script in the repository.
#   devtools/format.sh           rewrite files in place
#   devtools/format.sh --check   only report what would change; exit 1 if anything would
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

source lib/log.sh
source devtools/format/files.sh
source devtools/format/shfmt.sh
source devtools/format/if_blocks.sh

check_formatting() {
  local file inline_ifs
  local is_clean=true

  if ! is_shfmt_clean; then
    is_clean=false
  fi

  while IFS= read -r file; do
    if ! has_if_padding "$file"; then
      log_warn "$file: missing empty line around an if block"
      is_clean=false
    fi

    inline_ifs="$(get_inline_ifs "$file")"

    if [[ -n "$inline_ifs" ]]; then
      log_warn "if body must start on its own line: $inline_ifs"
      is_clean=false
    fi
  done < <(get_script_files)

  if [[ $is_clean == false ]]; then
    exit 1
  fi
}

format_files() {
  local file

  while IFS= read -r file; do
    if has_if_padding "$file"; then
      continue
    fi

    pad_if_blocks "$file"
    echo "$file"
  done < <(get_script_files)

  run_shfmt
}

main() {
  assert_shfmt_installed

  if [[ "${1:-}" == "--check" ]]; then
    check_formatting
    return 0
  fi

  format_files
}

main "$@"
