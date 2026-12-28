#!/usr/bin/env bash
# Pi-hole v6 (native, not Docker): DNS for the Pi and both Wi-Fi networks, DHCP for both Wi-Fi networks.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

GRAVITY_REBUILD=gravity-rebuild # pending marker: adlists changed and gravity not yet rebuilt

install_pihole() {
  if is_pihole_installed; then
    log_skip "Pi-hole already installed"
    return 0
  fi

  assert_port_free 53 "systemd-resolved or dnsmasq? stop it first"

  log_step "installing Pi-hole (unattended)"
  # The v6 installer runs unattended when a pihole.toml already exists.
  write_file /etc/pihole/pihole.toml "[dns]
  upstreams = $upstreams_json"

  local installer
  installer="$(mktemp)"
  download_file https://install.pi-hole.net "$installer"
  bash "$installer" --unattended
  rm -f "$installer"
  mark_pending "$GRAVITY_REBUILD"
}

configure_dns() {
  log_step "DNS"
  set_pihole_setting dns.upstreams "$upstreams_json"
  set_pihole_setting dns.interface "$WAN_IFACE"
  set_pihole_setting dns.listeningMode LOCAL # answer every directly attached subnet
}

# Replaces the whole list, including records added in the web UI.
configure_local_hosts() {
  local records=()
  local record

  while IFS= read -r record; do
    records+=("$record")
  done < <(get_local_host_records)

  log_step "local DNS names"
  set_pihole_setting dns.hosts "$(to_json_array ${records[@]+"${records[@]}"})"
}

configure_dhcp() {
  local wifi24_ip="${WIFI24_ADDR%/*}"
  local wifi5_ip="${WIFI5_ADDR%/*}"
  local wifi5_lease=24h

  log_step "DHCP"
  # Main range = 2.4 GHz network. Clients get the Pi's address on their own subnet as DNS.
  set_pihole_setting dhcp.start "$WIFI24_DHCP_START"
  set_pihole_setting dhcp.end "$WIFI24_DHCP_END"
  set_pihole_setting dhcp.router "$wifi24_ip"
  set_pihole_setting dhcp.active true

  # Second range = 5 GHz network. Pi-hole's UI knows one range only, so it goes in as raw
  # dnsmasq lines. No netmask: dnsmasq takes it from the interface address.
  set_pihole_setting misc.dnsmasq_lines "$(to_json_array \
    "dhcp-range=set:wifi5,$WIFI5_DHCP_START,$WIFI5_DHCP_END,$wifi5_lease" \
    "dhcp-option=tag:wifi5,option:router,$wifi5_ip" \
    "dhcp-option=tag:wifi5,option:dns-server,$wifi5_ip")"
}

# The web password is stored hashed with a fresh salt, so it cannot be compared; remember what was set instead.
apply_web_password() {
  if is_secret_applied pihole-password "$PIHOLE_PASSWORD"; then
    log_skip "Pi-hole password unchanged"
    return 0
  fi

  log_step "Pi-hole password"
  pihole setpassword "$PIHOLE_PASSWORD"
  remember_secret pihole-password "$PIHOLE_PASSWORD"
}

restart_if_config_changed() {
  if ! is_pending "$PIHOLE_RESTART"; then
    log_skip "Pi-hole config unchanged"
    return 0
  fi

  log_step "restarting pihole-FTL"
  systemctl restart pihole-FTL
  clear_pending "$PIHOLE_RESTART"
}

get_adlist_addresses() { run_pihole_sql "SELECT address FROM adlist ORDER BY address;"; }

sync_adlists() {
  local lists_before lists_after have_adlists_changed was_rebuild_pending
  local wanted_sql="" url

  log_step "adlists"
  was_rebuild_pending="$(to_bool is_pending "$GRAVITY_REBUILD")"
  mark_pending "$GRAVITY_REBUILD"
  lists_before="$(get_adlist_addresses)"

  for url in "${adlists[@]}"; do
    run_pihole_sql "INSERT OR IGNORE INTO adlist (address, comment) VALUES ('$url', 'pi-router setup');"
    wanted_sql+="${wanted_sql:+,}'$url'"
  done

  if [[ "$SHOULD_REMOVE_UNLISTED_ADLISTS" == true && -n "$wanted_sql" ]]; then
    run_pihole_sql "DELETE FROM adlist WHERE address NOT IN ($wanted_sql);"
  fi

  lists_after="$(get_adlist_addresses)"
  have_adlists_changed="$(to_bool [ "$lists_before" != "$lists_after" ])"

  if [[ $have_adlists_changed == false && $was_rebuild_pending == false ]]; then
    clear_pending "$GRAVITY_REBUILD"
    log_skip "adlists unchanged"
    return 0
  fi

  pihole -g
  clear_pending "$GRAVITY_REBUILD"
}

main() {
  load_config
  assert_root
  assert_var_set PIHOLE_PASSWORD

  read -r -a upstreams <<<"$PIHOLE_UPSTREAMS"
  read -r -a adlists <<<"$PIHOLE_ADLISTS"
  upstreams_json="$(to_json_array "${upstreams[@]}")"

  install_pihole
  configure_dns
  configure_local_hosts
  configure_dhcp
  apply_web_password
  restart_if_config_changed
  sync_adlists
}

main
