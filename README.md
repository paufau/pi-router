# pi-router

Scripts that turn a Raspberry Pi 5 into a Wi-Fi router with two access points (2.4 GHz and 5 GHz), NAT to the ISP network, and Pi-hole for DNS and DHCP. They run on a clean Raspberry Pi OS install.

## Topology

```
internet ── ISP router 192.168.100.1
                    │
                  eth0  192.168.100.100/24 (static)
              ┌─────┴──────────────────────────┐
              │ Raspberry Pi 5                 │
              │ NAT (MASQUERADE out of eth0)   │
              │ Pi-hole: DNS + DHCP            │
              └──┬──────────────────────────┬──┘
   wlan1  192.168.50.1/24          wlan0  192.168.51.1/24
   Intel AX210 (M.2 HAT, PCIe)     built-in Wi-Fi (brcmfmac)
   SSID 22br2, 2.4 GHz             SSID 22br2_5G, 5 GHz, channel 44, 80 MHz
   DHCP .10–.250                   DHCP .10–.250
```

## Configuration

| Item | Value |
|---|---|
| Board, OS | Raspberry Pi 5 Model B, Raspberry Pi OS Lite on Debian 13 (trixie), kernel 6.12 |
| Timezone, locale | `Asia/Tbilisi`, `en_GB.UTF-8` |
| Wi-Fi country | `GE` (`cfg80211.ieee80211_regdom=GE` in `cmdline.txt`) |
| Networking | NetworkManager with three connections: `Wired connection 1`, `22br2`, `22br2_5G` |
| `eth0` | `192.168.100.100/24`, gateway `192.168.100.1`, DNS `8.8.8.8, 8.8.4.4` |
| `wlan1` (iwlwifi, AX210) | AP `22br2`, band `bg`, automatic channel, WPA2-PSK, `192.168.50.1/24` |
| `wlan0` (brcmfmac) | AP `22br2_5G`, band `a`, channel 44, width 80, WPA2/CCMP, PMF off, `192.168.51.1/24` |
| Forwarding | `net.ipv4.ip_forward=1` in `/etc/sysctl.d/99-ip-forward.conf` |
| NAT | iptables (nft backend): `-t nat -A POSTROUTING -o eth0 -j MASQUERADE`, saved to `/etc/iptables/rules.v4` by `netfilter-persistent` |
| Pi-hole | v6, service `pihole-FTL`, web UI on ports 80 and 443 |
| DNS | upstreams `8.8.8.8, 8.8.4.4`, `dns.listeningMode = LOCAL` |
| Local names | `PIHOLE_LOCAL_HOSTS` in `dns.hosts`: `pihome` and `pihome.lan` → `192.168.100.101` |
| DHCP, 2.4 GHz | Pi-hole's built-in DHCP: `192.168.50.10–250`, router `192.168.50.1` |
| DHCP, 5 GHz | `misc.dnsmasq_lines` in `pihole.toml` (below) |
| Blocklists | `hagezi/dns-blocklists … adblock/popupads.txt` only |
| mDNS | avahi reflector between `eth0` and both Wi-Fi interfaces (`enable-reflector=yes` in `/etc/avahi/avahi-daemon.conf`) |

Pi-hole's settings hold one DHCP range, so the 5 GHz range is passed to dnsmasq as raw lines:

```
dhcp-range=set:wifi5,192.168.51.10,192.168.51.250,24h
dhcp-option=tag:wifi5,option:router,192.168.51.1
dhcp-option=tag:wifi5,option:dns-server,192.168.51.1
```

The AX210 firmware does not allow an access point on 5 or 6 GHz. That is why the AX210 serves 2.4 GHz and the built-in radio serves 5 GHz.

## Deploying to a new Pi

1. Flash Raspberry Pi OS Lite (64-bit, trixie) with Raspberry Pi Imager. In the Imager settings, enable SSH and set the user and the hostname (for example `pirouter`). The scripts do not set the hostname. Pi-hole answers DNS queries for it, so Wi-Fi clients reach the router as `pirouter` or `pirouter.lan`, and `pirouter.local` works over mDNS.
2. On the Pi, set the Wi-Fi country by hand before anything else. Run `sudo raspi-config`, open **Localisation Options → WLAN Country** and pick your country. Without this step the access points fail to start.
3. Get the scripts:

   ```bash
   sudo apt-get update && sudo apt-get install -y git
   git clone https://github.com/paufau/pi-router.git
   cd pi-router
   ```

4. Create `.env` and fill in the timezone, Wi-Fi country, SSIDs and passwords at the top of the file. The addresses, DHCP ranges and channels below them have working defaults; change them only if they do not fit your network:

   ```bash
   cp .env.example .env
   nano .env
   ```

5. Install the system packages and firmware, then reboot:

   ```bash
   sudo ./setup.sh system firmware
   sudo reboot
   ```

6. After the reboot, configure the router:

   ```bash
   cd pi-router
   sudo ./setup.sh wifi-ap nat pihole mdns wan
   ```

   The `wan` module runs last because it gives `eth0` its static address. If you are connected over SSH on a different address, the session drops at that point and the change still completes.

7. Reconnect on the static address and check the result:

   ```bash
   cd pi-router
   sudo ./setup.sh verify
   ```

`sudo ./setup.sh` with no arguments runs every module in the same order. If a reboot is needed first (the Wi-Fi country changed or the kernel was upgraded), the `wifi-ap` module stops and tells you why. Reboot and run the command again.

In `.env`, write one `NAME=value` per line. Values are read literally, so a password can contain `$`, `#` or spaces. The two SSIDs must differ.

Every module is safe to run again. A re-run with unchanged settings leaves the running network alone: it does not restart the access points, `eth0` or Pi-hole.
