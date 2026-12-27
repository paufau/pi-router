#!/usr/bin/env bash
# Preconditions. Each assert_* stops the module with a clear message when it does not hold.

assert_root() {
  if [[ $EUID -ne 0 ]]; then
    die "run as root (sudo)"
  fi
}

# assert_var_set <NAME...>
assert_var_set() {
  local name
  for name in "$@"; do
    if [[ -z "${!name:-}" ]]; then
      die "$name is not set (put it in .env, see .env.example)"
    fi
  done
}

# assert_min_length <NAME> <min>
assert_min_length() {
  local name=$1 min=$2
  local value="${!name:-}"

  if ((${#value} < min)); then
    die "$name must be at least $min characters"
  fi
}

# assert_one_of <NAME> <allowed...>
assert_one_of() {
  local name=$1 allowed
  shift
  for allowed in "$@"; do
    if [[ "${!name:-}" == "$allowed" ]]; then
      return 0
    fi
  done
  die "$name must be one of: $*"
}

# assert_different <NAME> <OTHER_NAME>: the two variables must hold different values.
assert_different() {
  local name=$1 other_name=$2

  if [[ "${!name:-}" == "${!other_name:-}" ]]; then
    die "$name and $other_name must be different"
  fi
}

assert_no_reboot_pending() {
  local reboot_reason
  reboot_reason="$(get_reboot_reason)"

  if [[ -n "$reboot_reason" ]]; then
    die "reboot first ($reboot_reason), then run this again"
  fi
}

# assert_port_free <port> <hint>
assert_port_free() {
  local port=$1 hint=$2

  if is_port_in_use "$port"; then
    die "port $port is already in use ($hint)"
  fi
}
