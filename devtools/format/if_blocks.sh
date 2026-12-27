#!/usr/bin/env bash
# Two rules shfmt has no option for:
#   - an `if` body never sits on the `if` line
#   - an `if` block has an empty line before and after it, unless it starts or ends the enclosing block

# get_padded_script <file>: the file's text with the missing empty lines around `if` blocks added.
get_padded_script() {
  local file=$1

  awk '
    {
      code = $0
      sub(/^[ \t]+/, "", code)

      is_if_start = (code ~ /^if /)
      is_block_end = (code ~ /^(\}|done|fi|else|elif|esac|;;)/)
      opens_block = (previous ~ /(\{|do|then|else|\))$/)

      if (is_if_start && previous != "" && !opens_block && previous !~ /^#/) {
        print ""
      }

      if (was_fi && code != "" && !is_block_end) {
        print ""
      }

      print $0
      was_fi = (code == "fi")
      previous = code
    }
  ' "$file"
}

# has_if_padding <file>: true if no empty line is missing.
has_if_padding() {
  local file=$1
  [[ "$(get_padded_script "$file")" == "$(<"$file")" ]]
}

# pad_if_blocks <file>: rewrite the file with the missing empty lines added.
pad_if_blocks() {
  local file=$1 padded
  padded="$(get_padded_script "$file")"
  printf '%s\n' "$padded" >"$file"
}

# get_inline_ifs <file>: "file:line:text" for every `if` whose body is on the same line.
get_inline_ifs() {
  local file=$1
  grep -nHE '^[[:space:]]*if .*; then .+' "$file" || true
}
