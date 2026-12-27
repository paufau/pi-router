#!/usr/bin/env bash
# Small on-disk markers, so work that a run started but did not finish is picked up by the next run.

STATE_DIR=/var/lib/pi-router
REBOOT_MARKER=/run/pi-router-reboot-required # /run is emptied on boot, so a reboot clears it

# ---------- pending work ----------

# get_pending_marker <name>: path of the marker file for that piece of work.
get_pending_marker() {
  local name=$1
  echo "$STATE_DIR/pending-${name//[^A-Za-z0-9_.-]/_}"
}

# mark_pending <name>: call BEFORE changing something that needs a follow-up step (restart, rebuild).
mark_pending() {
  mkdir -p "$STATE_DIR"
  touch "$(get_pending_marker "$1")"
}

is_pending() { [[ -f "$(get_pending_marker "$1")" ]]; }

# clear_pending <name>: call AFTER the follow-up step succeeded.
clear_pending() { rm -f "$(get_pending_marker "$1")"; }

# ---------- reboot ----------

# request_reboot <reason>
request_reboot() {
  local reason=$1
  write_file "$REBOOT_MARKER" "$reason"
}

# get_reboot_reason: why a reboot is needed; prints nothing if none is.
get_reboot_reason() {
  if [[ -f "$REBOOT_MARKER" ]]; then
    cat "$REBOOT_MARKER"
    return 0
  fi

  if [[ -f /var/run/reboot-required ]]; then
    echo "a package upgrade asked for it"
    return 0
  fi

  if [[ ! -d "/lib/modules/$(uname -r)" ]]; then
    echo "the kernel was upgraded"
  fi
}

# ---------- remembered secrets ----------

get_sha256() { printf '%s' "$1" | sha256sum | cut -d ' ' -f 1; }

# is_secret_applied <name> <secret>: true if this exact secret was recorded by remember_secret.
is_secret_applied() {
  local name=$1 secret=$2
  has_file_content "$STATE_DIR/applied-$name.sha256" "$(get_sha256 "$secret")"
}

# remember_secret <name> <secret>: record a hash of the secret, readable by root only.
remember_secret() {
  local name=$1 secret=$2
  (
    umask 077
    write_file "$STATE_DIR/applied-$name.sha256" "$(get_sha256 "$secret")"
  )
}
