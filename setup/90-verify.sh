#!/usr/bin/env bash
# Read-only health check. Changes nothing.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

has_any_check_failed=false

# check <description> <command...>
check() {
  local description=$1
  shift

  if "$@" >/dev/null 2>&1; then
    printf '  \033[32mok\033[0m    %s\n' "$description"
    return 0
  fi

  printf '  \033[31mFAIL\033[0m  %s\n' "$description"
  has_any_check_failed=true
}

is_default_route_via() { ip route show default | grep -q "dev $1"; }
has_iface_addr() { ip -4 -o addr show dev "$1" | grep -qF " $2 "; }
is_iface_ap() { iw dev "$1" info | grep -q 'type AP'; }
is_internet_reachable() { ping -c1 -W3 8.8.8.8; }
is_forwarding_on() { grep -qx 1 /proc/sys/net/ipv4/ip_forward; }
is_forwarding_persisted() { grep -rqsE '^net\.ipv4\.ip_forward *= *1' /etc/sysctl.d/; }
is_masquerade_saved() { grep -q -- "-o $1 -j MASQUERADE" /etc/iptables/rules.v4; }
is_pihole_setting() { [[ "$(get_pihole_setting "$1")" == "$2" ]]; }
does_pihole_setting_contain() { get_pihole_setting "$1" | grep -qF "$2"; }
is_pihole_answering_dns() { dig +short +time=2 +tries=1 example.com @127.0.0.1 | grep -q .; }
does_name_resolve_to() { [[ "$(dig +short +time=2 +tries=1 "$1" @127.0.0.1)" == "$2" ]]; }
is_adlist_subscribed() { [[ "$(run_pihole_sql "SELECT COUNT(*) FROM adlist WHERE address = '$1' AND enabled = 1;")" == 1 ]]; }
has_gravity_domains() { [[ "$(run_pihole_sql "SELECT COUNT(*) FROM gravity;")" -gt 0 ]]; }
has_no_pending_work() { ! compgen -G "$STATE_DIR/pending-*"; }

check_wan() {
  echo "WAN"
  check "default route via $WAN_IFACE" is_default_route_via "$WAN_IFACE"

  if [[ "$WAN_MODE" == static ]]; then
    check "$WAN_IFACE has $WAN_ADDR" has_iface_addr "$WAN_IFACE" "$WAN_ADDR"
  fi

  check "internet reachable (ping 8.8.8.8)" is_internet_reachable
}

# check_access_point <ssid> <iface> <addr>
check_access_point() {
  local ssid=$1 iface=$2 addr=$3
  check "$ssid active" is_con_active "$ssid"
  check "$iface is an AP" is_iface_ap "$iface"
  check "$iface has $addr" has_iface_addr "$iface" "$addr"
}

check_wifi() {
  # A missing radio must show up as failed checks, not abort the report.
  local wifi24_iface wifi5_iface
  wifi24_iface="$(get_iface "$WIFI24_IFACE" 2>/dev/null)" || wifi24_iface=$WIFI24_IFACE
  wifi5_iface="$(get_iface "$WIFI5_IFACE" 2>/dev/null)" || wifi5_iface=$WIFI5_IFACE

  echo "Wi-Fi"
  check_access_point "$WIFI24_SSID" "$wifi24_iface" "$WIFI24_ADDR"
  check_access_point "$WIFI5_SSID" "$wifi5_iface" "$WIFI5_ADDR"
}

check_routing() {
  echo "Routing"
  check "ip_forward=1" is_forwarding_on
  check "ip_forward persisted in sysctl.d" is_forwarding_persisted
  check "MASQUERADE on $WAN_IFACE" has_iptables_rule nat POSTROUTING -o "$WAN_IFACE" -j MASQUERADE
  check "MASQUERADE saved in rules.v4" is_masquerade_saved "$WAN_IFACE"
  check "netfilter-persistent enabled" systemctl is-enabled netfilter-persistent
}

check_adlists() {
  local adlists url
  read -r -a adlists <<<"$PIHOLE_ADLISTS"

  for url in "${adlists[@]}"; do
    check "adlist $url" is_adlist_subscribed "$url"
  done

  if [[ ${#adlists[@]} -gt 0 ]]; then
    check "gravity has blocked domains" has_gravity_domains
  fi
}

check_pihole() {
  local address name

  echo "Pi-hole"
  check "pihole-FTL running" systemctl is-active pihole-FTL
  check "DNS listening on :53" is_port_in_use 53
  check "DHCP listening on :67" is_port_in_use 67
  check "dhcp.active = true" is_pihole_setting dhcp.active true
  check "dhcp.start = $WIFI24_DHCP_START" is_pihole_setting dhcp.start "$WIFI24_DHCP_START"
  check "5 GHz DHCP range configured" does_pihole_setting_contain misc.dnsmasq_lines "$WIFI5_DHCP_START"
  check "Pi-hole answers DNS" is_pihole_answering_dns

  while read -r address name; do
    check "$name resolves to $address" does_name_resolve_to "$name" "$address"
  done < <(get_local_host_records)

  check_adlists
}

check_mdns() {
  if [[ "$SHOULD_REFLECT_MDNS" != true ]]; then
    return 0
  fi

  echo "mDNS"
  check "avahi-daemon running" systemctl is-active avahi-daemon
  check "reflector enabled" is_mdns_reflector_on
}

# An interrupted module leaves a pending marker; the router can look healthy while a step is still owed.
check_setup() {
  echo "Setup"
  check "no unfinished setup steps (rerun the modules if this fails)" has_no_pending_work
}

main() {
  load_config
  assert_root
  assert_var_set WIFI24_SSID WIFI5_SSID

  check_wan
  check_wifi
  check_routing
  check_pihole
  check_mdns
  check_setup

  if [[ $has_any_check_failed == true ]]; then
    exit 1
  fi
}

main
