#!/usr/bin/env bash
# Which files the formatter covers.

FORMAT_TARGETS=(setup.sh .githooks lib setup devtools)

# Every shell script under the targets, one path per line (shfmt detects them by extension and shebang).
get_script_files() {
  shfmt -f "${FORMAT_TARGETS[@]}"
}
