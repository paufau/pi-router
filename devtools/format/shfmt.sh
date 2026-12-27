#!/usr/bin/env bash
# shfmt, with the settings from .editorconfig.

assert_shfmt_installed() {
  if ! command -v shfmt >/dev/null; then
    die "shfmt is not installed: brew install shfmt (or apt install shfmt)"
  fi
}

# Prints a diff of what shfmt would change; false if it would change anything.
is_shfmt_clean() {
  shfmt -d "${FORMAT_TARGETS[@]}"
}

# Rewrites the files in place and prints the ones it changed.
run_shfmt() {
  shfmt -l -w "${FORMAT_TARGETS[@]}"
}
