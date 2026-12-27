#!/usr/bin/env bash
# Two access points via NetworkManager. Addresses are static; DHCP/DNS come from Pi-hole (50-pihole).
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

# delete_other_access_points <iface> <con to keep>: an AP profile left over from an old SSID would
# still autoconnect on this radio with the old name and password.
delete_other_access_points() {
  local iface=$1 kept_con=$2 uuid

  while IFS= read -r uuid; do
    if [[ -z "$uuid" ]]; then
      continue
    fi

    log_step "removing old access point profile $uuid on $iface"
    nmcli con delete uuid "$uuid"
  done < <(get_other_access_points "$iface" "$kept_con")
}

# configure_access_point <iface> <ssid> <psk> <band> <addr> [extra nmcli properties...]
# The NetworkManager connection is named after the SSID.
configure_access_point() {
  local iface=$1 ssid=$2 psk=$3 band=$4 addr=$5
  shift 5
  local con=$ssid

  log_step "AP $ssid on $iface ($addr)"
  delete_other_access_points "$iface" "$con"

  if ! has_con "$con"; then
    nmcli con add type wifi ifname "$iface" con-name "$con" ssid "$ssid"
  fi

  apply_con_settings "$con" \
    connection.interface-name "$iface" \
    connection.autoconnect yes \
    802-11-wireless.ssid "$ssid" \
    802-11-wireless.mode ap \
    802-11-wireless.band "$band" \
    wifi-sec.key-mgmt wpa-psk \
    wifi-sec.psk "$psk" \
    ipv4.method manual \
    ipv4.addresses "$addr" \
    ipv4.gateway "" \
    ipv6.method disabled \
    "$@"
}

# AX210: 2.4 GHz only. Intel firmware (LAR) marks 5/6 GHz as no-IR, so it cannot host an AP there.
configure_24ghz_access_point() {
  # An empty value resets the channel to auto. nmcli rejects a literal 0 once the band is set.
  configure_access_point "$wifi24_iface" "$WIFI24_SSID" "$WIFI24_PSK" bg "$WIFI24_ADDR" \
    802-11-wireless.channel "$WIFI24_CHANNEL"
}

# Built-in brcmfmac: WPA2/CCMP only and PMF off, otherwise clients fail to associate.
configure_5ghz_access_point() {
  local pmf_mode_disabled=1
  configure_access_point "$wifi5_iface" "$WIFI5_SSID" "$WIFI5_PSK" a "$WIFI5_ADDR" \
    802-11-wireless.channel "$WIFI5_CHANNEL" \
    802-11-wireless.channel-width "$WIFI5_WIDTH" \
    wifi-sec.proto rsn \
    wifi-sec.pairwise ccmp \
    wifi-sec.group ccmp \
    wifi-sec.pmf "$pmf_mode_disabled"
}

main() {
  load_config
  assert_root
  assert_var_set WIFI24_SSID WIFI24_PSK WIFI5_SSID WIFI5_PSK
  assert_min_length WIFI24_PSK 8
  assert_min_length WIFI5_PSK 8
  assert_different WIFI24_SSID WIFI5_SSID # the SSID is the connection name
  assert_no_reboot_pending

  detect_wifi_ifaces
  configure_24ghz_access_point
  configure_5ghz_access_point
}

main
