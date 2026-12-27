#!/usr/bin/env bash
# Firmware for the built-in radio and the Intel AX210 (M.2 HAT). Both come from Debian packages.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

is_ax210_present() { lspci 2>/dev/null | grep -qi 'AX210'; }
is_iwlwifi_loaded() { get_iface_by_driver iwlwifi >/dev/null; }

load_iwlwifi() {
  if ! is_ax210_present; then
    log_warn "no Intel AX210 on PCIe: check the HAT/FFC cable (lspci)"
    return 0
  fi

  if is_iwlwifi_loaded; then
    log_skip "iwlwifi already loaded"
    return 0
  fi

  log_step "loading iwlwifi"
  modprobe iwlwifi || true
  sleep 3

  if is_iwlwifi_loaded; then
    return 0
  fi

  log_warn "iwlwifi interface still missing: reboot, then check 'dmesg | grep iwlwifi'"
}

main() {
  load_config
  assert_root

  log_step "firmware packages"
  install_packages firmware-brcm80211 firmware-iwlwifi
  load_iwlwifi
}

main
