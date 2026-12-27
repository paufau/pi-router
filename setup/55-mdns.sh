#!/usr/bin/env bash
# mDNS reflector between $WAN_IFACE and the Wi-Fi networks.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

AVAHI_RESTART=avahi-restart

# Avahi reads no drop-in directory, so this replaces the whole file:
# the package's defaults plus allow-interfaces and the reflector switch.
get_avahi_config() {
  local reflector_switch=no

  if [[ "$SHOULD_REFLECT_MDNS" == true ]]; then
    reflector_switch=yes
  fi

  printf '%s\n' \
    "[server]" \
    "use-ipv4=yes" \
    "use-ipv6=yes" \
    "allow-interfaces=$WAN_IFACE,$wifi24_iface,$wifi5_iface" \
    "ratelimit-interval-usec=1000000" \
    "ratelimit-burst=1000" \
    "" \
    "[wide-area]" \
    "enable-wide-area=yes" \
    "" \
    "[publish]" \
    "publish-hinfo=no" \
    "publish-workstation=no" \
    "" \
    "[reflector]" \
    "enable-reflector=$reflector_switch"
}

write_avahi_config() {
  local avahi_config
  avahi_config="$(get_avahi_config)"

  if has_file_content "$AVAHI_CONFIG" "$avahi_config"; then
    return 0
  fi

  mark_pending "$AVAHI_RESTART"
  write_file "$AVAHI_CONFIG" "$avahi_config"
}

restart_if_config_changed() {
  if ! is_pending "$AVAHI_RESTART"; then
    log_skip "mDNS reflector unchanged"
    return 0
  fi

  log_step "mDNS reflector (SHOULD_REFLECT_MDNS=$SHOULD_REFLECT_MDNS)"
  systemctl enable avahi-daemon >/dev/null
  systemctl restart avahi-daemon
  clear_pending "$AVAHI_RESTART"
}

main() {
  load_config
  assert_root

  # Off and never switched on: leave avahi as the system has it.
  if [[ "$SHOULD_REFLECT_MDNS" != true ]] && ! is_mdns_reflector_on; then
    log_skip "mDNS reflector off (SHOULD_REFLECT_MDNS=false)"
    return 0
  fi

  detect_wifi_ifaces
  install_packages avahi-daemon
  write_avahi_config
  restart_if_config_changed
}

main
