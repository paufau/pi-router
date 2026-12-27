#!/usr/bin/env bash
# Network interfaces, NetworkManager connections, mDNS, ports, iptables.

# ---------- interfaces ----------

# get_iface_by_driver <driver>: name of the interface that driver owns, e.g. iwlwifi -> wlan1.
get_iface_by_driver() {
  local wanted_driver=$1 iface_dir driver
  for iface_dir in /sys/class/net/*; do
    if [[ ! -e "$iface_dir/device/driver" ]]; then
      continue
    fi

    driver="$(basename "$(readlink -f "$iface_dir/device/driver")")"

    if [[ "$driver" == "$wanted_driver" ]]; then
      basename "$iface_dir"
      return 0
    fi
  done
  return 1
}

# get_iface <spec>: "wlan0" -> wlan0, "driver:iwlwifi" -> whichever interface that driver owns.
get_iface() {
  local spec=$1 driver iface

  if [[ "$spec" != driver:* ]]; then
    if [[ ! -e "/sys/class/net/$spec" ]]; then
      die "interface $spec not found"
    fi

    echo "$spec"
    return 0
  fi

  driver="${spec#driver:}"
  iface="$(get_iface_by_driver "$driver")" ||
    die "no interface with driver '$driver' (firmware missing? reboot after the wifi-firmware module and rerun)"
  echo "$iface"
}

# Sets $wifi24_iface and $wifi5_iface; dies if either radio is missing.
detect_wifi_ifaces() {
  wifi24_iface="$(get_iface "$WIFI24_IFACE")"
  wifi5_iface="$(get_iface "$WIFI5_IFACE")"
}

# ---------- NetworkManager ----------

has_con() { nmcli con show "$1" >/dev/null 2>&1; }
is_con_active() { [[ "$(nmcli -g GENERAL.STATE con show "$1" 2>/dev/null)" == activated ]]; }

# get_con_on_iface <iface>: name of the connection currently active on the interface.
get_con_on_iface() { nmcli -g GENERAL.CONNECTION dev show "$1"; }

# Stored settings only (lowercase keys): no runtime state, no last-used timestamp.
get_con_settings() {
  nmcli -s con show "$1" | grep '^[a-z0-9-]*\.' | grep -v '^connection\.timestamp'
}

# apply_con_settings <con> <property value...>: change settings, then (re)activate the connection
# only if something really changed or it is down, so re-runs do not drop live clients.
# The pending marker covers a run that changed the settings but died before activating them.
apply_con_settings() {
  local con=$1
  shift
  local settings_before settings_after
  local has_settings_changed is_already_active was_activation_pending
  local activation="activate-$con"

  was_activation_pending="$(to_bool is_pending "$activation")"
  mark_pending "$activation"

  settings_before="$(get_con_settings "$con")"
  nmcli con mod "$con" "$@"
  settings_after="$(get_con_settings "$con")"

  has_settings_changed="$(to_bool [ "$settings_before" != "$settings_after" ])"
  is_already_active="$(to_bool is_con_active "$con")"

  if [[ $has_settings_changed == false && $is_already_active == true && $was_activation_pending == false ]]; then
    clear_pending "$activation"
    log_skip "$con unchanged"
    return 0
  fi

  nmcli con up "$con"
  clear_pending "$activation"
}

# get_other_access_points <iface> <con to keep>: UUIDs of other AP-mode connections bound to the interface.
get_other_access_points() {
  local iface=$1 kept_con=$2
  local uuid con_name con_iface con_mode

  while IFS=: read -r uuid _; do
    {
      read -r con_name
      read -r con_iface
      read -r con_mode
    } < <(nmcli -g connection.id,connection.interface-name,802-11-wireless.mode con show "$uuid")

    if [[ "$con_iface" == "$iface" && "$con_mode" == ap && "$con_name" != "$kept_con" ]]; then
      echo "$uuid"
    fi
  done < <(nmcli -g UUID,TYPE con show | grep ':802-11-wireless$')
}

# ---------- mDNS ----------

AVAHI_CONFIG=/etc/avahi/avahi-daemon.conf

is_mdns_reflector_on() { grep -qsx 'enable-reflector=yes' "$AVAHI_CONFIG"; }

# ---------- ports ----------

# is_port_in_use <port>: true if anything listens on that TCP or UDP port.
is_port_in_use() { ss -lntuH "sport = :$1" | grep -q .; }

# ---------- iptables ----------

# has_iptables_rule / ensure_iptables_rule <table> <chain and rule...>
has_iptables_rule() {
  local table=$1
  shift
  iptables -t "$table" -C "$@" 2>/dev/null
}

ensure_iptables_rule() {
  local table=$1
  shift

  if has_iptables_rule "$table" "$@"; then
    return 0
  fi

  iptables -t "$table" -A "$@"
}
