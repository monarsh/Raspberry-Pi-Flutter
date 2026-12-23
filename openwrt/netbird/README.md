# NetBird for OpenWrt 21.02

This directory builds two packages for OpenWrt 21.02:

| Package | Contents |
| --- | --- |
| `netbird` | NetBird 0.85.2 (one static binary), service, firewall zone |
| `luci-app-netbird` | LuCI page **VPN > NetBird**: status, login, peers, settings |

The OpenWrt 21.02 feed has no NetBird package, and its Go 1.18 is too old to compile NetBird.
`build.sh` therefore uses the Go version that NetBird specifies, and does not need the OpenWrt SDK.

## Build

```bash
openwrt/netbird/build.sh mipsel_24kc
```

Without an argument, the script builds all 26 architectures. `--list` prints them.
The packages go to `out/openwrt-21.02/`. The file names contain the OpenWrt version, for example `netbird_0.85.2-1_openwrt-21.02_mipsel_24kc.ipk`. `arc_*`, `powerpc_*` and `arm_fa526` are not possible, because Go does not support them.

## Requirements of the router

- 50 MB of free space in `/overlay`, and 128 MB of RAM or more. Routers with 16 MB of flash need [extroot](https://openwrt.org/docs/guide-user/additional-software/extroot_configuration).
- An official OpenWrt 21.02 image, because `opkg` must find kernel modules for the same kernel.

## Install

1. Find the architecture of the router:

   ```bash
   opkg print-architecture
   ```

2. Copy the two `.ipk` files to `/tmp` on the router.
3. Install them. `opkg` downloads the dependencies.

   ```bash
   opkg update && opkg install /tmp/netbird_*.ipk /tmp/luci-app-netbird_*.ipk
   ```

4. In LuCI, open **VPN > NetBird**. Select **Enable**. Enter a setup key, or leave it empty to log in with a browser.
5. Click **Save & Apply**. Without a setup key, the page then shows the login link.

## Use

- **Settings** are in `/etc/config/netbird`. The service applies them at each start, so they replace settings from `netbird up`.
- **Identity** is in `/etc/netbird/`. `sysupgrade` keeps it.
- **LAN to NetBird:** the installation adds the firewall zone `netbird` and a forwarding from `lan`, with masquerading.
- **NetBird to LAN:** add the LAN as a network in the NetBird dashboard, with this router as the routing peer. NetBird's access policies control this traffic.
- **Expiry:** a browser login expires (24 hours by default). For a router, use a setup key, or turn off login expiration for this peer in the dashboard.
- **DNS:** NetBird does not change the DNS of the router unless you select this in **Advanced**.
- **Log:** `logread -e netbird`

## Update or remove

`opkg` needs 45 MB of free space for the new version before it deletes the old one. If the router has less, remove the packages first. The settings and the identity stay:

```bash
opkg remove luci-app-netbird netbird
```

After the removal, the firewall zone `netbird`, `/etc/config/netbird` and `/etc/netbird/` stay. Delete them if you do not need them.

## Known message

`Can't find target 'prerouting_lan_rule'` appears when the firewall restarts. NetBird needs the IPv6 NAT table (`kmod-ipt-nat6`), and `fw3` does not fill that table completely. IPv4 rules and IPv6 filter rules are not affected.

## Tests

Tested in QEMU with the official OpenWrt 21.02.7 x86-64 image and a self-hosted NetBird 0.85.2 server:

- Installation, removal and reboot. Login with a browser and with a setup key.
- Traffic between the LAN, the router and a remote peer in both directions, with and without an access policy.
- Firewall reload and restart. Save, connect, disconnect and log out in LuCI. DNS, MTU and block-inbound settings.

The binaries of the other architectures start in QEMU user mode. They were not tested on a real router.
