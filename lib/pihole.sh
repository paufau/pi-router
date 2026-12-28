#!/usr/bin/env bash
# Pi-hole v6 settings and its adlist database.

PIHOLE_GRAVITY_DB=/etc/pihole/gravity.db
PIHOLE_RESTART=pihole-restart # pending marker: a setting was written and FTL not yet restarted

is_pihole_installed() { has_command pihole; }

get_pihole_setting() { pihole-FTL --config "$1"; }

# FTL prints arrays as "[ a, b ]" but takes them as JSON '["a","b"]': compare without quotes and spaces.
get_comparable_value() { sed 's/[" ]//g' <<<"$1"; }

# set_pihole_setting <key> <value>: write only when the value differs, so an unchanged re-run restarts nothing.
# A write marks the restart as pending first, so a run that dies before restarting is finished by the next one.
set_pihole_setting() {
  local key=$1 wanted=$2 current
  current="$(get_pihole_setting "$key")"

  if [[ "$(get_comparable_value "$current")" == "$(get_comparable_value "$wanted")" ]]; then
    return 0
  fi

  mark_pending "$PIHOLE_RESTART"
  pihole-FTL --config "$key" "$wanted" >/dev/null
}

# PIHOLE_LOCAL_HOSTS as lines of "<address> <name>", the form dns.hosts takes.
get_local_host_records() {
  local host

  for host in $PIHOLE_LOCAL_HOSTS; do
    echo "${host#*=} ${host%%=*}"
  done
}

run_pihole_sql() { pihole-FTL sqlite3 "$PIHOLE_GRAVITY_DB" "$1"; }
