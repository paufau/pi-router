#!/usr/bin/env bash
# IPv4 forwarding + masquerade Wi-Fi clients out of $WAN_IFACE. Uses the default iptables-nft backend.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

# On Debian 13 /etc/sysctl.conf is no longer read at boot; only /etc/sysctl.d/ is.
SYSCTL_FILE=/etc/sysctl.d/99-ip-forward.conf

enable_forwarding() {
  log_step "ip_forward"
  write_file "$SYSCTL_FILE" "net.ipv4.ip_forward=1"
  sysctl -q -p "$SYSCTL_FILE"
}

install_iptables() {
  # Answer the package's "save current rules?" questions up front; rules are saved explicitly below.
  echo iptables-persistent iptables-persistent/autosave_v4 boolean false | debconf-set-selections
  echo iptables-persistent iptables-persistent/autosave_v6 boolean false | debconf-set-selections
  install_packages iptables iptables-persistent
}

# allow_forwarding <lan iface>: clients out to the WAN, and only replies back in.
allow_forwarding() {
  local lan=$1
  ensure_iptables_rule filter FORWARD -i "$lan" -o "$WAN_IFACE" -j ACCEPT
  ensure_iptables_rule filter FORWARD -i "$WAN_IFACE" -o "$lan" \
    -m state --state RELATED,ESTABLISHED -j ACCEPT
}

add_nat_rules() {
  log_step "NAT via $WAN_IFACE"
  ensure_iptables_rule nat POSTROUTING -o "$WAN_IFACE" -j MASQUERADE
  allow_forwarding "$wifi24_iface"
  allow_forwarding "$wifi5_iface"
}

persist_rules() {
  netfilter-persistent save
  systemctl enable netfilter-persistent >/dev/null
}

main() {
  load_config
  assert_root

  detect_wifi_ifaces
  enable_forwarding
  install_iptables
  add_nat_rules
  persist_rules
}

main
