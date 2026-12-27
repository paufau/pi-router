#!/usr/bin/env bash
# Packages, timezone, locale, Wi-Fi regulatory country.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

update_packages() {
  log_step "apt update"
  run_apt_get update

  if [[ "$SHOULD_UPGRADE_SYSTEM" != true ]]; then
    log_skip "full-upgrade disabled (SHOULD_UPGRADE_SYSTEM=false)"
    return 0
  fi

  log_step "apt full-upgrade"
  run_apt_get full-upgrade
}

set_timezone() {
  log_step "timezone $TIMEZONE"
  timedatectl set-timezone "$TIMEZONE"
}

set_locale() {
  local current_locale
  current_locale="$(get_file_var /etc/default/locale LANG)"

  if [[ "$current_locale" == "$LOCALE" ]]; then
    log_skip "locale already $LOCALE"
    return 0
  fi

  log_step "locale $LOCALE"
  raspi-config nonint do_change_locale "$LOCALE"
}

set_wifi_country() {
  local current_country
  current_country="$(raspi-config nonint get_wifi_country 2>/dev/null || true)"

  if [[ "$current_country" == "$WIFI_COUNTRY" ]]; then
    log_skip "Wi-Fi country already $WIFI_COUNTRY"
    return 0
  fi

  log_step "Wi-Fi country $WIFI_COUNTRY"
  # Also writes cfg80211.ieee80211_regdom=XX to cmdline.txt.
  raspi-config nonint do_wifi_country "$WIFI_COUNTRY"
  request_reboot "Wi-Fi country changed to $WIFI_COUNTRY"
}

set_regional_settings() {
  if ! has_command raspi-config; then
    log_warn "raspi-config not found: set locale and Wi-Fi country ($WIFI_COUNTRY) by hand"
    return 0
  fi

  set_locale
  set_wifi_country
}

warn_if_reboot_required() {
  local reboot_reason
  reboot_reason="$(get_reboot_reason)"

  if [[ -z "$reboot_reason" ]]; then
    return 0
  fi

  log_warn "reboot before running the wifi-ap module: $reboot_reason"
}

main() {
  load_config
  assert_root
  assert_var_set TIMEZONE WIFI_COUNTRY

  update_packages
  install_packages network-manager iw pciutils curl rfkill
  set_timezone
  set_regional_settings
  rfkill unblock wifi || true
  warn_if_reboot_required
}

main
