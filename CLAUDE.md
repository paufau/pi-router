# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

Bash scripts that provision a Raspberry Pi 5 (Raspberry Pi OS Lite, Debian 13 trixie) as a Wi-Fi router: two NetworkManager access points, iptables NAT out of `eth0`, and a native Pi-hole v6 that serves DNS and DHCP. `README.md` has the topology and the full configuration table.

The scripts run on the Pi as root. They cannot be run on the development Mac: they call `nmcli`, `iptables`, `apt-get`, `pihole-FTL` and read `/sys/class/net`.

## Commands

```bash
devtools/format.sh            # format all shell scripts in place
devtools/format.sh --check    # report only; exit 1 if anything is unformatted (the pre-commit hook runs this)
bash -n <file>             # syntax check, the only check available off the Pi

# On the Pi:
sudo ./setup.sh                 # every module, in order
sudo ./setup.sh wifi-ap nat     # only modules whose file name contains these words
./setup.sh --list
sudo ./setup.sh verify          # read-only health check, changes nothing
```

`devtools/format.sh` needs `shfmt` (`brew install shfmt`). The pre-commit hook lives in `.githooks/` and is enabled per clone with `git config core.hooksPath .githooks`.

There is no test suite. `setup/90-verify.sh` is the closest thing: a read-only set of checks against a configured router.

## Working with the live router

The owner's router is reachable as `ssh admin@pirouter` (password auth). Treat it as read-only unless the user explicitly asks for a change: inspect with read commands, and never run any module except `90-verify.sh` against it without being told to.

To check a change against the live router without writing anything to it, concatenate the helper files, the lines of `.env` without the passwords and the body of `setup/90-verify.sh` into one script and pipe it to `ssh admin@pirouter 'sudo bash -s'`. Only `90-verify.sh` has ever been run on a device; the other modules have not.

## Architecture

`setup.sh` is a dispatcher: it selects files from `setup/` by substring and runs each one as a separate `bash` process. Modules share no state through it, so every module is runnable alone and starts the same way: source `lib/common.sh`, then `load_config` and `assert_root` inside `main`.

`lib/common.sh` turns on `set -euo pipefail`, sources the other helper files (`log`, `assert`, `fs`, `state`, `net`, `pihole`) and defines `load_config`. Config is one file: `.env` (gitignored, copied from `.env.example`). It holds the timezone, Wi-Fi country, SSIDs and passwords plus the network layout (addresses, DHCP ranges, channels). `load_env_file` parses it line by line and never executes it, so values are literal and a comment must be on its own line. `load_config` stops if `.env` is missing or lacks a variable that `.env.example` has, so a new setting must be added to `.env.example`. It also stops if a `SHOULD_*` flag is anything but `true` or `false`. The variables are deliberately not exported, so passwords do not reach child processes such as the Pi-hole installer.

Things that span several files:

- **Idempotent re-runs that do not disturb the network.** Every module must be safe to run again on a working router. `apply_con_settings` (`lib/net.sh`) snapshots a connection's stored settings before and after `nmcli con mod` and only runs `nmcli con up` if they differ or the connection is down. `set_pihole_setting` (`lib/pihole.sh`) writes only when the value differs. Gravity is rebuilt only on a fresh install or when the adlist table changed. The Pi-hole password is set only when it differs from the one last applied (a hash is kept in the state directory, because Pi-hole stores it salted). Keep this property when adding steps.
- **Interrupted runs are finished by the next run.** A step that needs a follow-up (activate a connection, restart `pihole-FTL`, rebuild gravity) calls `mark_pending` before it changes anything and `clear_pending` after the follow-up succeeds (`lib/state.sh`, markers in `/var/lib/pi-router`). "Nothing changed" is only trusted when no marker was left behind. Use the same pattern for any new change-then-apply step.
- **Reboot gate.** `00-system.sh` calls `request_reboot` when it changes the Wi-Fi country; `get_reboot_reason` also reports a kernel upgrade. `30-wifi-ap.sh` refuses to run while a reboot is pending. The marker is in `/run`, so the reboot clears it.
- **Module order matters.** `60-wan.sh` runs after everything else that changes the system, because re-addressing `eth0` drops the SSH session the run usually comes in on.
- **Wi-Fi interfaces are found by driver, not by name.** `WIFI24_IFACE=driver:iwlwifi` and `WIFI5_IFACE=driver:brcmfmac` are resolved by `get_iface`; `detect_wifi_ifaces` sets the globals `wifi24_iface` and `wifi5_iface` used by `30-wifi-ap.sh` and `40-nat.sh`. The radio-to-band mapping is fixed by hardware: the AX210 firmware refuses AP mode on 5/6 GHz, and the built-in brcmfmac radio needs WPA2/CCMP with PMF off.
- **The NetworkManager connection name is the SSID.** There is no separate connection-name setting, so the two SSIDs must differ (asserted), and `30-wifi-ap.sh` deletes any other AP-mode profile bound to the same radio so that a renamed SSID does not leave the old network behind.
- **Two DHCP ranges, one Pi-hole.** Pi-hole's own DHCP settings hold the 2.4 GHz range; the 5 GHz range goes in as raw dnsmasq lines through `misc.dnsmasq_lines`. `pihole-FTL --config` prints arrays as `[ a, b ]` but accepts JSON, so `get_comparable_value` strips quotes and spaces before comparing.
- **mDNS crosses the router through a reflector.** Wi-Fi clients sit behind NAT on their own subnets, so they would not see mDNS announcements from the ISP network (the `pi-home` file share, printers). `55-mdns.sh` writes the whole `/etc/avahi/avahi-daemon.conf` (avahi has no drop-in directory) with `enable-reflector` and `allow-interfaces` limited to `WAN_IFACE` and the two radios. It has not been run on a device.
- **`ip_forward` lives in `/etc/sysctl.d/`.** Debian 13 does not read `/etc/sysctl.conf` at boot.

## Code conventions

These were set by the owner and are enforced by review, and partly by `devtools/format.sh`.

- **Naming.** A function that returns a value starts with `get_` (or `to_` for a conversion). A predicate starts with `is_`, `has_` or `does_`. A function that acts starts with a verb (`write_file`, `apply_con_settings`, `ensure_iptables_rule`). Boolean variables start with `is_`, `has_`, `have_` or `should_` and hold the strings `true`/`false`; this includes config variables such as `SHOULD_UPGRADE_SYSTEM`.
- **Named conditions.** Store the result of a non-trivial condition in a named variable before testing it. `to_bool <command...>` exists for this: `is_already_active="$(to_bool is_con_active "$con")"`.
- **Early return over nesting.** Check the "nothing to do" case first, `log_skip`, `return 0`, then do the work unindented. Use explicit `return 0`, because a bare `return` passes on the last status and trips `set -e`.
- **Module shape.** Small named functions plus a `main` at the bottom that reads as a table of contents.
- **Helpers.** Output goes through `log_step` / `log_skip` / `log_warn` / `die`; preconditions through `assert_*`. Put a helper in `lib/` only when more than one module uses it.
- **`if` formatting.** The body never sits on the `if` line, and an `if` block has an empty line before and after it unless it opens or closes the enclosing block. `devtools/format.sh` adds the empty lines and reports one-line `if` statements, but does not rewrite those. `then` stays on the `if` line (shfmt requires it).
- **Secrets in argv.** The Wi-Fi passphrases and the Pi-hole password are passed to `nmcli` and `pihole` as arguments, so they are visible in the process list while a module runs. Neither tool offers another way to store them (`pihole setpassword` passes the value on as an argument internally even when it reads it from stdin). This is accepted, not an oversight.
- **Under `set -e`,** do not write `[[ cond ]] && action` as a statement; use `if`.

## Repository conventions

- Do not commit unless the user asks.
- `README.md` is in English and describes only the current setup: no history, no notes about what used to be configured, no comparisons with the live router.
