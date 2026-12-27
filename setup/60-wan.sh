#!/usr/bin/env bash
# Uplink on $WAN_IFACE. Runs after everything else that changes the system: changing the address
# drops an SSH session that came in over it, and with it the rest of the run.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

configure_static_wan() {
  local con=$1
  log_step "$WAN_IFACE ($con): static $WAN_ADDR via $WAN_GATEWAY"
  apply_con_settings "$con" \
    ipv4.method manual \
    ipv4.addresses "$WAN_ADDR" \
    ipv4.gateway "$WAN_GATEWAY" \
    ipv4.dns "$WAN_DNS"
}

configure_dhcp_wan() {
  local con=$1
  log_step "$WAN_IFACE ($con): DHCP"
  apply_con_settings "$con" \
    ipv4.method auto \
    ipv4.addresses "" \
    ipv4.gateway "" \
    ipv4.dns ""
}

main() {
  load_config
  assert_root
  assert_one_of WAN_MODE static dhcp

  local wan_con
  wan_con="$(get_con_on_iface "$WAN_IFACE")"

  if [[ -z "$wan_con" ]]; then
    die "no active NetworkManager connection on $WAN_IFACE (cable plugged in?)"
  fi

  if [[ "$WAN_MODE" == dhcp ]]; then
    configure_dhcp_wan "$wan_con"
    return 0
  fi

  configure_static_wan "$wan_con"
}

main
